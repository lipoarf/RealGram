#!/bin/bash
# Compiles everything of the masks and voices that is written in Swift outside the app's screens, and photographs the
# pickers in a simulator: ./run.sh <out folder>. The app's own modules under them are stand-ins (stubs/).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
WORK="$(mktemp -d)"
HERE="$ROOT/realgram/masks/pickers"
RG="$ROOT/submodules/RealGram"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
# iOS 15, as the app: what is newer has to be asked for.
TARGET=arm64-apple-ios15.0-simulator

# module <name> <strict|loose> <sources…>
module() {
    local name="$1" strict="$2"
    shift 2
    local flags=()
    [ "$strict" = strict ] && flags=(-warnings-as-errors)
    xcrun swiftc -parse-as-library -emit-library -static -emit-module -module-name "$name" -sdk "$SDK" -target "$TARGET" ${flags[@]+"${flags[@]}"} -I "$WORK" -emit-module-path "$WORK/$name.swiftmodule" -o "$WORK/lib$name.a" "$@"
    echo "$name: compiles"
}

module RealGramCore strict "$RG"/RealGramCore/Sources/*.swift
module RealGramIcons strict "$RG"/RealGramIcons/Sources/*.swift

mkdir -p "$WORK/RealGramFX"
cat > "$WORK/RealGramFX/module.modulemap" <<MAP
module RealGramFX {
    header "$RG/RealGramFX/PublicHeaders/RealGramFX/RGFacePose.h"
    header "$RG/RealGramFX/PublicHeaders/RealGramFX/RGVoiceFX.h"
    export *
}
MAP
printf 'import AVFoundation\n\npublic final class Camera {\n    public typealias Position = AVCaptureDevice.Position\n}\n' > "$WORK/Camera.swift"
module Camera loose "$WORK/Camera.swift" "$ROOT/submodules/Camera/Sources/CameraRoundVideoEffect.swift"
xcrun swiftc -typecheck -parse-as-library -warnings-as-errors -module-name RealGramMasks -sdk "$SDK" -target "$TARGET" -I "$WORK" -I "$WORK/RealGramFX" "$RG"/RealGramMasks/Sources/*.swift "$RG"/RealGramMasks/Sources/Engine/*.swift
echo "RealGramMasks: compiles"

for name in Display UIKitRuntimeUtils ComponentFlow GlassBackgroundComponent; do
    module "$name" loose "$HERE/stubs/$name.swift"
done
module RealGramEffectsUI strict "$RG"/RealGramEffectsUI/Sources/*.swift

# The placement under the circle, as the round video screen has it.
{ printf 'import UIKit\n\n'; sed -n '/^\/\/\/ Where the masks and the voices of a round video stand/,$p' "$ROOT/submodules/TelegramUI/Components/VideoMessageCameraScreen/Sources/VideoMessageCameraLayout.swift"; } > "$WORK/Placement.swift"

APP="$WORK/Pickers.app"
mkdir -p "$APP"
xcrun swiftc -module-name Pickers -sdk "$SDK" -target "$TARGET" -I "$WORK" -L "$WORK" -lRealGramEffectsUI -lRealGramIcons -lRealGramCore -lGlassBackgroundComponent -lComponentFlow -lUIKitRuntimeUtils -lDisplay -o "$APP/Pickers" "$HERE/main.swift" "$WORK/Placement.swift"
cp "$RG"/RealGramMasks/Resources/mask-*.png "$APP/"
cat > "$APP/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.realgram.pickers</string>
<key>CFBundleExecutable</key><string>Pickers</string>
<key>CFBundleName</key><string>Pickers</string>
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
found = [(d["name"], d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS" in runtime for d in devices if "Pro Max" in d["name"]]
print(sorted(found)[-1][1])')"
xcrun simctl bootstatus "$DEVICE" -b > /dev/null
xcrun simctl install "$DEVICE" "$APP"
shoot() {
    local name="$1"
    shift
    xcrun simctl launch --terminate-running-process "$DEVICE" org.realgram.pickers "$@" > /dev/null
    sleep 2
    xcrun simctl io "$DEVICE" screenshot "$OUT/$name.png" > /dev/null 2>&1
    echo "$name: photographed"
}
shoot round-dark round 402 874 0 dark robot demon
shoot round-light round 402 874 0 light none none
shoot round-393 round 393 852 0 light demon helium
shoot round-se round 375 667 0 dark fox radio
shoot round-keyboard round 402 874 336 dark skull robot
shoot voice-dark voice 402 0 0 dark none demon
shoot voice-light voice 402 0 0 light none none
