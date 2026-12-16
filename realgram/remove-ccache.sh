#!/bin/bash
# TDLib's CMake build (third-party/td) finds ccache through CMake's own search prefixes,
# such as /opt/homebrew, and then launches it by bare name. Bazel runs that genrule with
# PATH=/bin:/usr/bin:/usr/local/bin, so every compile fails with "ccache: command not found".
# CI machines with Homebrew's ccache installed must drop it before the build.
set -euo pipefail

if command -v brew >/dev/null 2>&1 && brew list --formula ccache >/dev/null 2>&1; then
  brew uninstall --ignore-dependencies --force ccache
fi

found="$(command -v ccache || true)"
if [ -n "$found" ]; then
  case "$(dirname "$found")" in
    /bin|/usr/bin|/usr/local/bin) ;;  # reachable from the genrule's PATH: harmless
    *) echo "ccache is still installed at $found, outside the build's PATH; remove it" >&2; exit 1 ;;
  esac
fi
echo "ccache: OK"
