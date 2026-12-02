#!/bin/bash
# Cross-compiles SmoothWheel.exe for Windows 10/11 (x64) on macOS using Zig.
# Usage: ./build.sh        (needs: brew install zig)
# Author: chillboizz
set -euo pipefail
cd "$(dirname "$0")"

command -v zig >/dev/null || { echo "zig not found — install it with: brew install zig"; exit 1; }
mkdir -p dist

# Icon from the shared logo: re-render only when the SVG changed.
if [[ ! -f src/SmoothWheel.ico || ../Icon/icon.svg -nt src/SmoothWheel.ico ]]; then
  xcrun swift make_ico.swift ../Icon/icon.svg src/SmoothWheel.ico
fi

# Version: VERSION from the caller (../build.sh release), else the latest vX.Y.Z git tag.
VERSION="${VERSION:-$(git tag -l 'v*' --sort=-v:refname | head -1 | sed 's/^v//')}"
VERSION="${VERSION:-1.1.0}"
IFS=. read -r V1 V2 V3 <<< "$VERSION"

# Zig does not forward -D to the resource compiler, so stamp the version into the
# resources with a throwaway wrapper next to resource.rc (relative paths keep working).
RC_WRAPPER=src/_versioned.rc
trap 'rm -f "$RC_WRAPPER"' EXIT
cat > "$RC_WRAPPER" <<EOF
#define SW_VER_COMMA ${V1:-0},${V2:-0},${V3:-0},0
#define SW_VER_STR "$VERSION"
#include "resource.rc"
EOF

zig cc -target x86_64-windows-gnu -O2 -s -Wall -Wextra \
  "-DAPP_VERSION=L\"$VERSION\"" \
  -Wl,--subsystem,windows \
  src/smoothwheel.c "$RC_WRAPPER" -o dist/SmoothWheel.exe \
  -luser32 -lgdi32 -lshell32 -ladvapi32 -lcomctl32 -ldwmapi
rm -f dist/*.pdb
echo "Built dist/SmoothWheel.exe (version $VERSION)"
