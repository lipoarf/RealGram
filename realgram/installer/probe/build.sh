#!/bin/bash
# Builds the probe app for iPhones, to be signed in ESign, and tries what a simulator can: ./build.sh <out folder>.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
WORK="$(mktemp -d)"

# app <sdk> <target> <folder> <more for the compiler>
app() {
    mkdir -p "$3"
    xcrun --sdk "$1" swiftc -O -warnings-as-errors -module-name Probe -target "$2" "${@:4}" -o "$3/Probe" "$ROOT"/submodules/RealGram/RealGramInstaller/Sources/*.swift "$ROOT/realgram/installer/probe/main.swift"
    cat > "$3/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.masezev.realgram.probe</string>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleName</key><string>Probe</string>
<key>CFBundleDisplayName</key><string>Проба</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
<key>LSRequiresIPhoneOS</key><true/>
<key>MinimumOSVersion</key><string>15.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Certificate</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>com.rsa.pkcs-12</string></array>
</dict></array>
<key>LSSupportsOpeningDocumentsInPlace</key><false/>
</dict></plist>
PLIST
    printf 'APPL????' > "$3/PkgInfo"
}
app iphoneos arm64-apple-ios15.0 "$WORK/Payload/Probe.app" & device=$!
# An app without an identifier of its own gets no keychain. A simulator reads it from the executable, not the signature.
cat > "$WORK/entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>application-identifier</key><string>ABCDE12345.com.masezev.realgram.probe</string></dict></plist>
PLIST
app iphonesimulator arm64-apple-ios15.0-simulator "$WORK/simulator/Probe.app" -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$WORK/entitlements.plist" & simulator=$!
wait $device
wait $simulator
codesign -s - "$WORK/Payload/Probe.app"
(cd "$WORK" && zip -qr "$OUT/RealGram-Proba.ipa" Payload)
echo "probe: built"

# The two ways a .p12 is encrypted: the old one of most sellers and the one OpenSSL 3 has.
mkdir "$WORK/certificates"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=RealGram Check" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2> /dev/null
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -passout pass:1 -out "$WORK/certificates/old.p12"
"$(brew --prefix openssl@3)/bin/openssl" pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -passout pass:1 -out "$WORK/certificates/new.p12"

DEVICE="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
found = [(d["name"], d["udid"]) for runtime, devices in json.load(sys.stdin)["devices"].items() if "iOS" in runtime for d in devices if d["name"].endswith("Pro")]
print(sorted(found)[-1][1])')"
xcrun simctl bootstatus "$DEVICE" -b > /dev/null
codesign -s - "$WORK/simulator/Probe.app"
xcrun simctl install "$DEVICE" "$WORK/simulator/Probe.app"
SIMCTL_CHILD_PROBE_CHECK="$WORK/certificates" xcrun simctl launch --console-pty "$DEVICE" com.masezev.realgram.probe > "$OUT/simulator.txt" 2>&1 & launched=$!
for _ in $(seq 60); do grep -q "CHECK FINISHED" "$OUT/simulator.txt" 2> /dev/null && break; sleep 1; done
kill $launched 2> /dev/null || true
cat "$OUT/simulator.txt"
xcrun simctl launch --terminate-running-process "$DEVICE" com.masezev.realgram.probe > /dev/null
sleep 4
xcrun simctl io "$DEVICE" screenshot "$OUT/probe.png" > /dev/null 2>&1
grep -q "CHECK FINISHED" "$OUT/simulator.txt"
if grep "FAILED" "$OUT/simulator.txt"; then exit 1; fi
echo "probe: works in a simulator"
