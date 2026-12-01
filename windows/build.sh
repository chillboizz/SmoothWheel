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

zig cc -target x86_64-windows-gnu -O2 -s -Wall -Wextra \
  -Wl,--subsystem,windows \
  src/smoothwheel.c src/resource.rc -o dist/SmoothWheel.exe \
  -luser32 -lgdi32 -lshell32 -ladvapi32 -lcomctl32 -ldwmapi
rm -f dist/*.pdb
echo "Built dist/SmoothWheel.exe"
