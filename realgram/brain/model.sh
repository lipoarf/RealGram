#!/bin/bash
# The language model and the engine that runs it on a phone, both pinned: ./model.sh model|engine|wrapper <out folder>.
set -euo pipefail
OUT="$(mkdir -p "$2" && cd "$2" && pwd)"
ROOT="$(cd "$(dirname "$0")" && pwd)"
ENGINE=v0.21.0
SPEC="$(python3 - "$ROOT/model.json" <<'PY'
import json, shlex, sys
with open(sys.argv[1], encoding="utf-8") as f:
    spec = json.load(f)
print(" ".join(shlex.quote(str(spec[k])) for k in ("url", "sha256", "size")))
PY
)"
read -r ADDRESS SHA SIZE <<< "$SPEC"

# file <address> <name> <sha256> [size]
file() {
    curl -fsSL --retry 5 --retry-all-errors -o "$OUT/$2" "$1"
    python3 - "$OUT/$2" "$3" "${4:-}" <<'PY'
import hashlib, os, sys
with open(sys.argv[1], "rb") as f:
    found = hashlib.file_digest(f, "sha256").hexdigest()
if found != sys.argv[2]:
    sys.exit(f"wrong checksum of {sys.argv[1]}: {found}")
if sys.argv[3] and os.path.getsize(sys.argv[1]) != int(sys.argv[3]):
    sys.exit(f"wrong size of {sys.argv[1]}: {os.path.getsize(sys.argv[1])}")
PY
}

case "$1" in
model)
    # Gemma 4 E2B by Google, Apache 2.0. URL, sha256 and size come from model.json, which the probe app bundles too.
    file "$ADDRESS" model.litertlm "$SHA" "$SIZE"
    ;;
engine)
    # LiteRT-LM by Google, Apache 2.0: the library for iPhones and simulators.
    file "https://github.com/google-ai-edge/LiteRT-LM/releases/download/$ENGINE/CLiteRTLM.xcframework.zip" engine.zip 1bc82b9f478bd4dff4435adf8c23ebf499aa1891c44240a79476b916c7fa5ec5
    unzip -q "$OUT/engine.zip" -d "$OUT"
    ;;
wrapper)
    # Its Swift side, as sources.
    export GIT_LFS_SKIP_SMUDGE=1
    git clone -q --depth 1 --branch "$ENGINE" --filter=blob:none --no-checkout https://github.com/google-ai-edge/LiteRT-LM.git "$OUT/source"
    [ "$(git -C "$OUT/source" rev-parse HEAD)" = a38b9962f8f24a65b23d2d870770e43d7da2c8f6 ]
    git -C "$OUT/source" sparse-checkout set --no-cone '/swift/*.swift' '!/swift/*Tests.swift'
    git -C "$OUT/source" checkout -q
    ;;
esac
