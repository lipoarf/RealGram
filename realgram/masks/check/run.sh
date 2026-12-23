#!/bin/bash
# Checks the masks and voices on a Mac: ./run.sh <out folder>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
WORK="$(mktemp -d)"
FX="$ROOT/submodules/RealGram/RealGramFX"
MASKS="$ROOT/submodules/RealGram/RealGramMasks"

clang++ -std=c++14 -O2 -Wall -Wextra -Werror -I"$FX/PublicHeaders" "$FX/Sources/RGFacePose.cpp" "$FX/Tests/face_test.cpp" -o "$WORK/face_test"
"$WORK/face_test"

mkdir -p "$WORK/RealGramFX"
cat > "$WORK/RealGramFX/module.modulemap" <<MAP
module RealGramFX {
    header "$FX/PublicHeaders/RealGramFX/RGFacePose.h"
    header "$FX/PublicHeaders/RealGramFX/RGVoiceFX.h"
    export *
}
MAP

# RealGram's logic, the choice of a mask and a voice among it.
mkdir -p "$WORK/core"
ln -s "$ROOT/submodules/RealGram/RealGramCore/Sources" "$WORK/core/Sources"
ln -s "$ROOT/submodules/RealGram/RealGramCore/Tests" "$WORK/core/Tests"
cat > "$WORK/core/Package.swift" <<PACKAGE
// swift-tools-version:5.9
import PackageDescription

let package = Package(name: "RealGramCore", platforms: [.macOS(.v13)], targets: [
    .target(name: "RealGramCore", path: "Sources"),
    .testTarget(name: "RealGramCoreTests", dependencies: ["RealGramCore"], path: "Tests")
])
PACKAGE
swift test --package-path "$WORK/core" > "$OUT/core-tests.txt" 2>&1 || { grep -E "error|failed" "$OUT/core-tests.txt" | head -40; exit 1; }
grep "Executed" "$OUT/core-tests.txt" | tail -1

# The app's own rules for warnings.
swiftc -typecheck -warnings-as-errors -module-name RealGramMasks -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios15.0 -I "$WORK/RealGramFX" "$MASKS"/Sources/Engine/*.swift
echo "engine: compiles for iOS"

clang++ -std=c++14 -O2 -I"$FX/PublicHeaders" -c "$FX/Sources/RGFacePose.cpp" -o "$WORK/pose.o"
clang++ -std=c++14 -O2 -I"$FX/PublicHeaders" -c "$FX/Sources/RGVoiceFX.cpp" -o "$WORK/voice.o"
swiftc -O -I "$WORK/RealGramFX" "$ROOT/realgram/masks/check/main.swift" "$MASKS"/Sources/Engine/*.swift "$WORK/pose.o" "$WORK/voice.o" -lc++ -o "$WORK/check"

# Old paintings: faces nobody minds being tried on.
fetch() {
    curl -sSfL --retry 3 --max-time 60 -A "Mozilla/5.0 (compatible; build-check)" "https://commons.wikimedia.org/wiki/Special:FilePath/$1?width=960" -o "$WORK/$2" || echo "not downloaded: $2"
}
fetch "Mona_Lisa%2C_by_Leonardo_da_Vinci%2C_from_C2RMF_retouched.jpg" gioconda.jpg &
fetch "1665_Girl_with_a_Pearl_Earring.jpg" pearl.jpg &
fetch "Albrecht_D%C3%BCrer_-_1500_self-portrait_%28High_resolution_and_detail%29.jpg" duerer.jpg &
wait
cd "$WORK"
"$WORK/check" "$MASKS/MetalResources/RealGramMasks.metal" "$MASKS/Resources" "$OUT" $(ls gioconda.jpg pearl.jpg duerer.jpg 2>/dev/null)
