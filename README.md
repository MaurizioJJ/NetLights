<p align="center"><img src="docs/icon.png" width="128" alt="Net Lights icon"></p>

<h1 align="center">Net Lights</h1>

<p align="center">
Two tiny menu-bar lights for your Mac that turn <b>orange</b> when your Wi-Fi drops to 2.4 GHz<br>
or when Tailscale gets stuck on a relay. Everything else stays quiet.
</p>

<p align="center"><img src="docs/hero.png" width="640" alt="Net Lights in the menu bar: white when all is well, orange when something needs a look"></p>

## Why

- **2.4 GHz Wi-Fi** is slower and busier than 5 GHz. Your Mac can fall back to it without telling you, and then calls, remote desktops and large downloads stutter.
- **Tailscale** first connects through a relay server, then upgrades to a direct connection. On macOS it sometimes stays on the relay until the app is restarted. Everything still works, only slower, so you do not notice.

The normal icons look the same in both cases. Net Lights replaces them with icons that change colour.

## What the lights mean

| Light | White | Orange | Other |
|-------|-------|--------|-------|
| **Wi-Fi fan** | Connected on 5 GHz or 6 GHz | Connected on 2.4 GHz | Slashed: Wi-Fi is off or not connected |
| **Dots** | Every active Tailscale device is connected directly | A device you are using has been on a relay for 60 seconds or more | Dimmed: Tailscale is not connected |

- Only devices you are exchanging traffic with count. Idle devices never turn the light orange.
- The 60-second wait prevents false alarms, because every Tailscale connection starts on a relay.
- A light that has nothing to watch is not shown: no Wi-Fi light on a Mac without Wi-Fi, and no dots without Tailscale.

> **Disclaimer:** Net Lights is a hobby project, written with a lot of help
> from AI ("vibe coded"). It is free and comes with no warranty. It only reads
> your network state; it never changes your Wi-Fi or Tailscale settings.

## What you need

| | |
| --- | --- |
| Mac | Apple silicon or Intel |
| macOS | 14 Sonoma or later. Only macOS 27 is tested. |
| Disk space | About 2 MB |
| Optional | [Tailscale](https://tailscale.com) for the dots light. [Bartender](https://www.macbartender.com) is supported but not needed. |

## Install

1. Download [`Net-Lights.dmg`](https://github.com/MaurizioJJ/NetLights/releases/latest/download/Net-Lights.dmg)
   (all versions: [Releases page](https://github.com/MaurizioJJ/NetLights/releases)), open
   it, and drag **Net Lights** into **Applications**.
2. Open it from Applications. macOS says it cannot check the app, because the
   app is not notarized by Apple. Click **Done**, then open **System Settings ›
   Privacy & Security**, scroll down, and click **Open Anyway**.
3. The lights appear in the menu bar. Keep the app in `/Applications`.

**Build from source instead** (needs the Xcode Command Line Tools,
`xcode-select --install`):

```sh
git clone https://github.com/MaurizioJJ/NetLights.git
cd NetLights
./Scripts/package-app.sh
```

The script runs the checks, builds the app, installs it to `/Applications/Net Lights.app` and opens it.

### Updates

The app checks the GitHub releases once a day. When a new version is available, the menu shows **Install Update**. Right-click a light for these controls:

- **Check for Updates** checks now and asks before it installs.
- **Update Automatically** installs new versions without asking. The app then restarts. It is off by default.

An update downloads the release DMG, checks that it holds this app with a valid signature, replaces the app in its folder, and restarts it. Only the downloaded app checks for updates. An app built from source does not.

Versions before 1.0.2 cannot update themselves. Install 1.0.2 by hand once.

### Permissions after an update

Net Lights is not signed with an Apple Developer ID. macOS links each permission to the exact build, so it asks again after **every update**. When you click the Tailscale light with Bartender installed, macOS asks whether Net Lights may control Bartender. Click **OK**. If you clicked **Don't Allow**, turn Net Lights on again in **System Settings → Privacy & Security → Automation**.

## Use

1. **Start at login:** right-click either light and choose **Open at Login**.
2. **Hide the original icons**, so only the lights are left:
   - Open **System Settings → Menu Bar**.
   - Under **Menu Bar Controls**, set **Wi-Fi** to **Don't Show in Menu Bar**.
   - Under **Allow in the Menu Bar**, turn off **Tailscale**.

   On macOS 14 and 15 the Wi-Fi setting is in **System Settings → Control Center → Wi-Fi**. Those versions have no switch for app icons, so the Tailscale icon stays.
3. **Left-click** a light to open the original app: the dots open Tailscale, the Wi-Fi fan opens **System Settings → Wi-Fi**.
4. **Right-click** a light for the details:
   - The Wi-Fi band and channel.
   - The Tailscale devices that are on a relay.
   - **Restart Tailscale**: quits and reopens Tailscale. This usually brings back direct connections.
   - **Open at Login** and **Quit**.

## How it works

- **Wi-Fi:** the band comes from Apple's CoreWLAN framework. macOS reports Wi-Fi changes at once. No Location permission is needed, because Net Lights never reads the network name.
- **Tailscale:** every 10 seconds Net Lights runs `tailscale status --json` from inside the Tailscale app. A device counts as relayed when it is online, in use, and has no direct address. Works with the standalone and the Mac App Store editions of Tailscale.
- **Privacy:** Net Lights sends nothing over the network and stores nothing.

## Build and test

```sh
swift run NetLightsChecks   # relay rule checks, plus a decode of your live Tailscale status
swift build                 # debug build
```

| File | Contents |
|------|----------|
| `Sources/NetLightsCore/Relay.swift` | The relay rule and the Wi-Fi bands |
| `Sources/NetLights/main.swift` | The menu-bar app |
| `Scripts/package-app.sh` | Build, sign and install |
| `Scripts/make-icon.swift` | Draws the app icon |

## What it puts on your Mac

Only the app: `/Applications/Net Lights.app` (about 2 MB). It keeps no
settings files. If you turn on **Open at Login**, macOS lists it under
**System Settings › General › Login Items**.

## Uninstall

1. Right-click a light, turn off **Open at Login**, then choose **Quit**.
2. Drag **Net Lights** from Applications to the Bin.
3. Optional: if you allowed it to control Bartender, run
   `tccutil reset AppleEvents io.github.mauriziojj.netlights` in Terminal to
   remove that permission.

## Support

Net Lights is free. If it helps you, you can buy me a coffee:

<a href='https://ko-fi.com/W2T22BGQGD' target='_blank'><img height='36' style='border:0px;height:36px;' src='https://storage.ko-fi.com/cdn/kofi6.png?v=6' border='0' alt='Buy Me a Coffee at ko-fi.com' /></a>

## License

MIT, Copyright (c) 2026 MaurizioJJ. See [LICENSE](LICENSE). Net Lights is not affiliated with Tailscale Inc. or Apple.
