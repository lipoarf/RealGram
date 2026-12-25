#!/bin/bash
# The language model and the engine that runs it on a phone, both pinned: ./model.sh model|engine|wrapper <out folder>.
set -euo pipefail
OUT="$(mkdir -p "$2" && cd "$2" && pwd)"
ENGINE=v0.21.0

# file <address> <name> <sha256>
file() {
    curl -fsSL --retry 5 --retry-all-errors -o "$OUT/$2" "$1"
    python3 - "$OUT/$2" "$3" <<'PY'
import hashlib, sys
with open(sys.argv[1], "rb") as f:
    found = hashlib.file_digest(f, "sha256").hexdigest()
sys.exit(0 if found == sys.argv[2] else f"wrong checksum of {sys.argv[1]}: {found}")
PY
}

case "$1" in
model)
    # Gemma 4 E2B by Google, Apache 2.0. The probe app downloads the same file: keep main.swift in step.
    file "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/c6a1202a829ddd234650c1adaebfa7215c935c8b/gemma-4-E2B-it.litertlm" model.litertlm 3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415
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
