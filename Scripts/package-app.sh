#!/bin/sh
# Builds Net Lights.app and installs it to /Applications. A menu-bar app must
# run from /Applications on macOS 27, or Bartender never shows its items.
#
# NETLIGHTS_OUTPUT=<folder> builds the download version there instead:
# universal (Apple silicon and Intel), signed ad hoc, not installed or opened.
set -eu

cd "$(dirname "$0")/.."
swift run NetLightsChecks
check=$(mktemp -d)/updater-check
swiftc -parse-as-library Sources/NetLights/Updater.swift Scripts/UpdaterCheck.swift -o "$check" && "$check"
out="${NETLIGHTS_OUTPUT:-}"
if [ -n "$out" ]; then
    swift build -c release --product NetLights --arch arm64 --arch x86_64
    bin=$(swift build -c release --product NetLights --arch arm64 --arch x86_64 --show-bin-path)
    app="$out/Net Lights.app"
else
    swift build -c release --product NetLights
    bin=.build/release
    app="/Applications/Net Lights.app"
    pkill -x NetLights 2>/dev/null || true
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/NetLights" "$app/Contents/MacOS/NetLights"
# Strip debug info: it holds the build machine's source paths.
strip -S -x "$app/Contents/MacOS/NetLights"
cp Packaging/Info.plist "$app/Contents/Info.plist"
# The download build updates itself from the GitHub releases.
[ -z "$out" ] || /usr/libexec/PlistBuddy -c "Add :UpdateRepo string MaurizioJJ/NetLights" "$app/Contents/Info.plist"

# App icon: draw the 1024 px master, then every size iconutil needs.
iconset=$(mktemp -d)/AppIcon.iconset
mkdir -p "$iconset" "$app/Contents/Resources"
swift Scripts/make-icon.swift "$iconset/icon_512x512@2x.png"
for size in 16 32 128 256 512; do
    sips -z $size $size "$iconset/icon_512x512@2x.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    [ $size = 512 ] || sips -z $double $double "$iconset/icon_512x512@2x.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

# A certificate keeps the code identity stable across rebuilds, so the
# Bartender automation permission is not asked again. Ad hoc otherwise.
identity=$(security find-identity -v -p codesigning 2>/dev/null |
    awk -F'"' '/Apple Development/ { print $2; exit }')
[ -z "$out" ] || identity=""
codesign --force --sign "${identity:--}" "$app"
codesign --verify --strict "$app"

if [ -n "$out" ]; then echo "Built: $app"; exit 0; fi
open "$app"
echo "Installed: $app"
