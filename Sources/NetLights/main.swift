import AppKit
import CoreWLAN
import NetLightsCore
import ServiceManagement

/// Two menu-bar lights that stand in for the real Tailscale and Wi-Fi icons.
/// Orange = Tailscale is relaying, or Wi-Fi is on 2.4 GHz. Left-click opens
/// Tailscale or Wi-Fi settings; right-click shows details.
@MainActor
final class NetLights: NSObject, NSApplicationDelegate, CWEventDelegate {
    /// The standalone build of Tailscale or the Mac App Store build: the
    /// running one first, else the installed one. Checked on every use, so an
    /// install or switch while Net Lights runs is picked up.
    static var tailscaleBundleID: String {
        let ids = ["io.tailscale.ipn.macsys", "io.tailscale.ipn.macos"]
        return ids.first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
            ?? ids.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
            ?? ids[0]
    }
    /// If Bartender hides the real Tailscale icon, a left-click asks it to
    /// open the real menu. The real Wi-Fi item cannot be pressed by script on
    /// macOS 27 (AXError -25204), so the Wi-Fi light opens Wi-Fi settings.
    static var bartenderTailscale: String { "plist:status:\(tailscaleBundleID)::Item-0" }
    static let wifiSettings = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension")!
    static let repository = URL(string: "https://github.com/MaurizioJJ/NetLights")!

    private let tailscaleItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let wifiItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var tracker = RelayTracker()
    private var tailscaleRunning = false
    /// Tailscale's own state name (Running, Stopped, NeedsLogin…); nil when unreadable.
    private var backendState: String?
    private var relayed: [String] = []
    private var band = WiFiBand.disconnected
    private var channel: Int?
    private var polling = false
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.start()
        // Fixed names let Bartender remember each item's place.
        tailscaleItem.autosaveName = "NetLightsTailscale"
        wifiItem.autosaveName = "NetLightsWiFi"
        for item in [tailscaleItem, wifiItem] {
            item.button?.target = self
            item.button?.action = #selector(clicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        let wifi = CWWiFiClient.shared()
        wifi.delegate = self
        for event in [CWEventType.powerDidChange, .linkDidChange, .bssidDidChange] {
            try? wifi.startMonitoringEvent(with: event)
        }
        // After sleep, relay timers are stale: start the grace time again.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                self.tracker.reset()
                self.refreshWiFi()
                self.pollTailscale()
            }
        }
        refreshWiFi()
        pollTailscale()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { @MainActor in
                self.refreshWiFi()
                self.pollTailscale()
            }
        }
    }

    // MARK: - Wi-Fi

    nonisolated func powerStateDidChangeForWiFiInterface(withName interfaceName: String) { wifiChanged() }
    nonisolated func linkDidChangeForWiFiInterface(withName interfaceName: String) { wifiChanged() }
    nonisolated func bssidDidChangeForWiFiInterface(withName interfaceName: String) { wifiChanged() }
    nonisolated private func wifiChanged() { Task { @MainActor in self.refreshWiFi() } }

    private func refreshWiFi() {
        let interface = CWWiFiClient.shared().interface()
        // A Mac without Wi-Fi hardware (a Mac mini on Ethernet) shows no Wi-Fi light.
        wifiItem.isVisible = interface != nil
        let current = interface?.wlanChannel()
        channel = current?.channelNumber
        if interface?.powerOn() != true {
            band = .off
        } else if interface?.interfaceMode() == CWInterfaceMode.none {
            band = .disconnected
        } else {
            switch current?.channelBand {
            case .band2GHz: band = .ghz2
            case .band5GHz: band = .ghz5
            case .band6GHz: band = .ghz6
            default: band = .disconnected
            }
        }
        let symbol = (band == .off || band == .disconnected) ? "wifi.slash" : "wifi"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Wi-Fi")!
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))!
        if band.isWarning {
            let orange = image.withSymbolConfiguration(.init(paletteColors: [.systemOrange]))!
            orange.isTemplate = false
            wifiItem.button?.image = orange
        } else {
            image.isTemplate = true
            wifiItem.button?.image = image
        }
        wifiItem.button?.toolTip = wifiLine
        wifiItem.button?.setAccessibilityLabel(wifiLine)
        drawTailscale()  // its visibility depends on the Wi-Fi light
    }

    /// Nil on a Mac without Wi-Fi hardware.
    private var wifiLine: String? {
        guard wifiItem.isVisible else { return nil }
        if band == .off || band == .disconnected { return "Wi-Fi: \(band.label)" }
        return channel.map { "Wi-Fi: \(band.label) · channel \($0)" } ?? "Wi-Fi: \(band.label)"
    }

    // MARK: - Tailscale

    private func pollTailscale() {
        guard !polling else { return }
        polling = true
        let cli = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.tailscaleBundleID)?
            .appendingPathComponent("Contents/MacOS/Tailscale")
        Task.detached {
            let status = cli.flatMap(Self.readStatus)
            await MainActor.run {
                self.polling = false
                self.backendState = status?.BackendState
                self.tailscaleRunning = status?.BackendState == "Running"
                if let status, self.tailscaleRunning {
                    self.relayed = self.tracker.update(status)
                } else {
                    self.tracker.reset()
                    self.relayed = []
                }
                self.drawTailscale()
            }
        }
    }

    nonisolated private static func readStatus(cli: URL) -> TailscaleStatus? {
        let process = Process()
        process.executableURL = cli
        process.arguments = ["status", "--json"]
        // Without a TERM variable (an app opened at login has none) the
        // Tailscale binary starts as the GUI and prints no status.
        process.environment = ProcessInfo.processInfo.environment.merging(["TAILSCALE_BE_CLI": "1"]) { $1 }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // A normal run takes ~30 ms. Stop a hung one after 5 s, so the light
        // never freezes; the next poll tries again.
        let timeout = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        return try? JSONDecoder().decode(TailscaleStatus.self, from: data)
    }

    private var tailscaleLine: String {
        guard let backendState else { return "Tailscale: not running" }
        if !tailscaleRunning { return "Tailscale: not connected (\(backendState))" }
        if !relayed.isEmpty { return "Tailscale relayed: " + relayed.joined(separator: ", ") }
        if tracker.waiting { return "Tailscale: waiting for a direct connection" }
        return "Tailscale: all active peers direct"
    }

    /// Tailscale's 3×3 dot grid: middle row and bottom centre bright.
    private func drawTailscale() {
        // Without Tailscale installed there is nothing to watch, but one light
        // always stays, so the app can still be quit.
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.tailscaleBundleID) != nil
        tailscaleItem.isVisible = installed || !wifiItem.isVisible
        let warning = tailscaleRunning && !relayed.isEmpty
        let color: NSColor = warning ? .systemOrange : .black
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            for row in 0..<3 {
                for column in 0..<3 {
                    let bright = row == 1 || (row == 2 && column == 1)
                    color.withAlphaComponent(bright ? 1 : 0.35).setFill()
                    NSBezierPath(ovalIn: NSRect(x: 1.5 + Double(column) * 5.5, y: 1.5 + Double(row) * 5.5,
                                                width: 4, height: 4)).fill()
                }
            }
            return true
        }
        image.isTemplate = !warning
        tailscaleItem.button?.image = image
        tailscaleItem.button?.appearsDisabled = !tailscaleRunning
        tailscaleItem.button?.toolTip = tailscaleLine
        tailscaleItem.button?.setAccessibilityLabel(tailscaleLine)
    }

    // MARK: - Clicks

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let item = sender == wifiItem.button ? wifiItem : tailscaleItem
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu(on: item)
        } else {
            openReal(item === wifiItem)
        }
    }

    /// Tailscale: Bartender shows the hidden real item and clicks it, or the
    /// Tailscale app opens without Bartender. Wi-Fi: Wi-Fi settings.
    private func openReal(_ wifi: Bool) {
        if wifi {
            NSWorkspace.shared.open(Self.wifiSettings)
            return
        }
        var error: NSDictionary?
        NSAppleScript(source: "tell application id \"com.surteesstudios.Bartender\" to activate \"\(Self.bartenderTailscale)\"")?
            .executeAndReturnError(&error)
        if error != nil, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.tailscaleBundleID) {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    private func showMenu(on item: NSStatusItem) {
        let menu = NSMenu()
        if let wifiLine { menu.addItem(withTitle: wifiLine, action: nil, keyEquivalent: "") }
        menu.addItem(withTitle: tailscaleLine, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.tailscaleBundleID) != nil {
            menu.addItem(withTitle: "Restart Tailscale", action: #selector(restartTailscale), keyEquivalent: "").target = self
        }
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        Updater.shared.addMenuItems(to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "About Net Lights", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Help and Source Code…", action: #selector(openRepository), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Net Lights", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// Quitting and reopening the app restores direct connections when
    /// Tailscale is stuck on relays.
    @objc private func restartTailscale() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.tailscaleBundleID)
        else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.tailscaleBundleID)
        running.forEach { $0.terminate() }
        Task {
            for _ in 0..<20 where running.contains(where: { !$0.isTerminated }) {
                try? await Task.sleep(for: .milliseconds(500))
            }
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            tracker = RelayTracker()
            pollTailscale()
        }
    }

    /// The standard About panel, with the licence and the repository link.
    @objc private func showAbout() {
        let credits = NSMutableAttributedString(
            string: "Free and open source under the MIT License.\nNot affiliated with Tailscale Inc. or Apple.\n\n",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        credits.append(NSAttributedString(string: Self.repository.absoluteString,
                                          attributes: [.font: NSFont.systemFont(ofSize: 11), .link: Self.repository]))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func openRepository() { NSWorkspace.shared.open(Self.repository) }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        try? service.status == .enabled ? service.unregister() : service.register()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = NetLights()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
