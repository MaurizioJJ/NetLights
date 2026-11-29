import Foundation

/// The parts of `tailscale status --json` that decide the Tailscale light.
public struct TailscaleStatus: Decodable {
    public struct Peer: Decodable {
        public let HostName: String?
        public let Online: Bool?
        public let Active: Bool?
        public let CurAddr: String?
    }
    public let BackendState: String
    public let Peer: [String: Peer]?
}

/// Decides which peers count as relayed.
///
/// Tailscale starts every connection on a relay and then upgrades it, so a
/// peer counts only after it has been active without a direct address for
/// `grace` seconds. Idle peers never have a direct address; they are ignored.
public struct RelayTracker {
    public let grace: TimeInterval
    /// Relayed since when, by peer key (host names can repeat).
    private var relayedSince: [String: Date] = [:]
    /// True while a peer is relayed but still inside the grace time.
    public private(set) var waiting = false

    public init(grace: TimeInterval = 60) { self.grace = grace }

    /// Forget all timers: after sleep, or while Tailscale is not running.
    public mutating func reset() {
        relayedSince = [:]
        waiting = false
    }

    /// Returns the host names of the peers that are relayed now, sorted.
    public mutating func update(_ status: TailscaleStatus, now: Date = Date()) -> [String] {
        var seen: [String: Date] = [:]
        var names: [String: String] = [:]
        for (key, peer) in status.Peer ?? [:]
        where peer.Online == true && peer.Active == true && (peer.CurAddr ?? "").isEmpty {
            seen[key] = relayedSince[key] ?? now
            names[key] = peer.HostName ?? key
        }
        relayedSince = seen
        let over = seen.filter { now.timeIntervalSince($0.value) >= grace }
        waiting = over.count < seen.count
        return over.keys.compactMap { names[$0] }.sorted()
    }
}

/// Wi-Fi band as the light shows it.
public enum WiFiBand: Equatable {
    case off, disconnected, ghz2, ghz5, ghz6

    /// Only 2.4 GHz is a warning.
    public var isWarning: Bool { self == .ghz2 }

    public var label: String {
        switch self {
        case .off: return "Off"
        case .disconnected: return "Not connected"
        case .ghz2: return "2.4 GHz"
        case .ghz5: return "5 GHz"
        case .ghz6: return "6 GHz"
        }
    }
}
