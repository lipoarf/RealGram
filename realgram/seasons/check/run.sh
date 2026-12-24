#!/bin/bash
# Compiles the season overlay and photographs it over a made-up app in a simulator: ./run.sh <out folder>.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
WORK="$(mktemp -d)"
SEASONS="$ROOT/submodules/RealGram/RealGramSeasons"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
# iOS 15, as the app: what is newer has to be asked for.
TARGET=arm64-apple-ios15.0-simulator

xcrun swiftc -parse-as-library -warnings-as-errors -emit-library -static -emit-module -module-name RealGramSeasons -sdk "$SDK" -target "$TARGET" -emit-module-path "$WORK/RealGramSeasons.swiftmodule" -o "$WORK/libRealGramSeasons.a" "$SEASONS"/Sources/*.swift
echo "RealGramSeasons: compiles"

APP="$WORK/Seasons.app"
mkdir -p "$APP/RealGramSeasonsBundle.bundle"
xcrun swiftc -module-name Seasons -sdk "$SDK" -target "$TARGET" -I "$WORK" -L "$WORK" -lRealGramSeasons -o "$APP/Seasons" "$ROOT/realgram/seasons/check/main.swift"
cp "$SEASONS"/Resources/*.png "$APP/RealGramSeasonsBundle.bundle/"
cat > "$APP/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.realgram.seasons</string>
<key>CFBundleExecutable</key><string>Seasons</string>
<key>CFBundleName</key><string>Seasons</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>15.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
echo "app: built"

DEVICE="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [(d["name"], d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS" in runtime for d in devices if d["name"].endswith("Pro")]
print(sorted(found)[-1][1])')"
xcrun simctl bootstatus "$DEVICE" -b > /dev/null
xcrun simctl install "$DEVICE" "$APP"
for season in sakura winter autumn; do
    for look in "light list" "dark chat"; do
        read -r mode screen <<< "$look"
        xcrun simctl launch --terminate-running-process "$DEVICE" org.realgram.seasons "$season" "$mode" "$screen" > /dev/null
        # Long enough for the small snow to be all the way down.
        sleep 14
        xcrun simctl io "$DEVICE" screenshot "$OUT/$season-$screen-1.png" > /dev/null 2>&1
        sleep 1
        xcrun simctl io "$DEVICE" screenshot "$OUT/$season-$screen-2.png" > /dev/null 2>&1
        echo "$season $mode $screen: photographed"
    done
done
