#!/bin/bash
# RealGramCore's tests on the Mac itself, without Bazel.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
mkdir -p "$WORK/Sources" "$WORK/Tests"
cp -R "$ROOT/submodules/RealGram/RealGramCore/Sources" "$WORK/Sources/RealGramCore"
cp -R "$ROOT/submodules/RealGram/RealGramCore/Tests" "$WORK/Tests/RealGramCoreTests"
cat > "$WORK/Package.swift" <<'PACKAGE'
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RealGramCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "RealGramCore"),
        .testTarget(name: "RealGramCoreTests", dependencies: ["RealGramCore"])
    ]
)
PACKAGE
swift test --package-path "$WORK"
