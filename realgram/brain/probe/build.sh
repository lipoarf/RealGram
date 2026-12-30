#!/bin/bash
# Builds the probe app that runs a language model on an iPhone, to be signed in ESign, and tries it in a simulator:
# ./build.sh <out folder>.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
WORK="$(mktemp -d)"
bash "$ROOT/model.sh" model "$WORK/model" & model=$!
bash "$ROOT/model.sh" engine "$WORK/engine" & engine=$!
bash "$ROOT/model.sh" wrapper "$WORK/wrapper" & wrapper=$!
wait $engine
wait $wrapper

# app <sdk> <target> <engine's slice> <folder>
app() {
    local frameworks="$WORK/engine/CLiteRTLM.xcframework/$3" library="$WORK/library-$1"
    mkdir -p "$4/Frameworks" "$library"
    xcrun --sdk "$1" swiftc -O -wmo -parse-as-library -suppress-warnings -module-name LiteRTLM -target "$2" -F "$frameworks" \
        -emit-library -static -emit-module -emit-module-path "$library/LiteRTLM.swiftmodule" -o "$library/libLiteRTLM.a" "$WORK"/wrapper/source/swift/*.swift
    xcrun --sdk "$1" swiftc -O -wmo -warnings-as-errors -module-name Brain -target "$2" -F "$frameworks" -I "$library" -L "$library" -lLiteRTLM \
        -framework CLiteRTLM -Xlinker -rpath -Xlinker @executable_path/Frameworks -o "$4/Brain" "$ROOT"/probe/*.swift
    cp -R "$frameworks/CLiteRTLM.framework" "$4/Frameworks/"
    rm -rf "$4/Frameworks/CLiteRTLM.framework/Headers" "$4/Frameworks/CLiteRTLM.framework/Modules"
    cp "$ROOT/questions.json" "$4/questions.json"
    cp "$ROOT/model.json" "$4/model.json"
    cat > "$4/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.masezev.realgram.brain</string>
<key>CFBundleExecutable</key><string>Brain</string>
<key>CFBundleName</key><string>Brain</string>
<key>CFBundleDisplayName</key><string>Проба ИИ</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
<key>LSRequiresIPhoneOS</key><true/>
<key>MinimumOSVersion</key><string>15.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
    printf 'APPL????' > "$4/PkgInfo"
    codesign -f -s - "$4/Frameworks/CLiteRTLM.framework"
    codesign -f -s - "$4"
}
app iphoneos arm64-apple-ios15.0 ios-arm64 "$WORK/Payload/Brain.app" & device=$!
app iphonesimulator arm64-apple-ios15.0-simulator ios-arm64-simulator "$WORK/simulator/Brain.app" & simulator=$!
wait $device
wait $simulator
(cd "$WORK" && zip -qr "$OUT/RealGram-Proba-AI.ipa" Payload)
ls -l "$OUT"
echo "probe: built"

DEVICE="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [(d["name"], d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS" in runtime for d in devices if d["name"].endswith("Pro")]
print(sorted(found)[-1][1])')"
xcrun simctl bootstatus "$DEVICE" -b > /dev/null
xcrun simctl install "$DEVICE" "$WORK/simulator/Brain.app"
xcrun simctl launch "$DEVICE" com.masezev.realgram.brain
sleep 15
xcrun simctl io "$DEVICE" screenshot "$OUT/probe.png" > /dev/null 2>&1
wait $model
SIMCTL_CHILD_PROBE_CHECK="$WORK/model/model.litertlm" xcrun simctl launch --terminate-running-process --console-pty "$DEVICE" com.masezev.realgram.brain > "$OUT/simulator.txt" 2>&1 & launched=$!
for _ in $(seq 600); do
    grep -q "CHECK F" "$OUT/simulator.txt" 2> /dev/null && break
    kill -0 $launched 2> /dev/null || break
    sleep 1
done
kill $launched 2> /dev/null || true
tail -c 6000 "$OUT/simulator.txt"
grep -q "CHECK FINISHED" "$OUT/simulator.txt"
echo "probe: answers in a simulator"
