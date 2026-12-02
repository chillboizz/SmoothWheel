#!/bin/bash
# Builds SmoothWheel.app into ./build, and optionally installs or releases it.
#
# Usage:
#   ./build.sh                    build for this Mac's chip
#   ./build.sh install            build, copy to ~/Applications and launch
#   ./build.sh release [BUMP]     release the next version, where BUMP is
#                                   patch (default) 1.2.3 -> 1.2.4   bug fixes only
#                                   minor           1.2.3 -> 1.3.0   new features
#                                   major           1.2.3 -> 2.0.0
#                                   1.4.0           exactly this version
#   ./build.sh release ... --dry-run   build the DMG and show the release notes, then stop:
#                                      no CHANGELOG edit, no tag, no push, no release
#
# The version comes from the latest vX.Y.Z git tag; a release adds the next one. The release
# notes are the "Chưa phát hành" section of CHANGELOG.md, which the release then turns into
# that version's section.
#
# Environment (plain build / install):
#   VERSION=1.2.0  -> override the version shown in Finder / About
#   UNIVERSAL=1    -> one binary for Apple silicon and Intel
#
# release needs the GitHub CLI (brew install gh && gh auth login). If Zig is installed
# (brew install zig), the Windows exe is built and attached too.
# Author: chillboizz
set -euo pipefail
cd "$(dirname "$0")"

NAME=SmoothWheel
AUTHOR=chillboizz
BUNDLE_ID=com.$AUTHOR.smoothwheel
APP="build/$NAME.app"

die() { echo "error: $*" >&2; exit 1; }

UNRELEASED="## [Chưa phát hành]"

# Version of the latest vX.Y.Z tag, or 1.1.0 before the first release.
latest_version() {
  local v
  v="$(git tag -l 'v*' --sort=-v:refname 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1)"
  echo "${v#v}" | grep . || echo 1.1.0
}

# next_version 1.2.3 minor -> 1.3.0
next_version() {
  local major minor patch
  IFS=. read -r major minor patch <<< "$1"
  case "$2" in
    patch) echo "$major.$minor.$((patch + 1))" ;;
    minor) echo "$major.$((minor + 1)).0" ;;
    major) echo "$((major + 1)).0.0" ;;
    *) [[ "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "BUMP must be patch, minor, major or X.Y.Z (got '$2')"
       echo "$2" ;;
  esac
}

# The body of the "Chưa phát hành" section of CHANGELOG.md, without surrounding blank lines.
unreleased_notes() {
  [[ -f CHANGELOG.md ]] || die "CHANGELOG.md not found"
  awk -v head="$UNRELEASED" '
    $0 == head { inside = 1; next }
    inside && /^## / { exit }
    inside { print }
  ' CHANGELOG.md | sed -e '/./,$!d' | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}'
}

# MARK: - Build

build_app() {
  local version="${VERSION:-$(latest_version)}"
  local build_number="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"

  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

  # App icon: re-render only when the SVG changed.
  if [[ ! -f Icon/AppIcon.icns || Icon/icon.svg -nt Icon/AppIcon.icns ]]; then
    xcrun swift Icon/make_icon.swift Icon/icon.svg Icon/AppIcon.icns
  fi
  cp Icon/AppIcon.icns "$APP/Contents/Resources/"

  if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    for arch in arm64 x86_64; do
      xcrun swiftc -O -swift-version 5 -target "$arch-apple-macos13" \
        -o "build/$NAME-$arch" Sources/main.swift
    done
    lipo -create -output "$APP/Contents/MacOS/$NAME" "build/$NAME-arm64" "build/$NAME-x86_64"
    rm -f "build/$NAME-arm64" "build/$NAME-x86_64"
  else
    xcrun swiftc -O -swift-version 5 \
      -target "$(uname -m)-apple-macos13" \
      -o "$APP/Contents/MacOS/$NAME" Sources/main.swift
  fi

  cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build_number</string>
  <key>NSHumanReadableCopyright</key><string>© $(date +%Y) $AUTHOR</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSBluetoothAlwaysUsageDescription</key><string>SmoothWheel đọc % pin của chuột Bluetooth để hiện trên thanh menu. / SmoothWheel reads your Bluetooth mouse battery level to show it in the menu bar.</string>
</dict>
</plist>
EOF

  # Ad-hoc signature. Accessibility permission is tied to the signature, so every
  # install resets it (see install_app) and you switch SmoothWheel on again in Accessibility.
  codesign --force --sign - "$APP"
  echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/$NAME"), version $version)"
}

# MARK: - Install

install_app() {
  pkill -x "$NAME" || true
  # Wait for the old instance to exit, otherwise `open` just re-activates it.
  for _ in {1..50}; do pgrep -x "$NAME" >/dev/null || break; sleep 0.1; done
  # The ad-hoc signature changes every build, and a stale Accessibility entry makes the
  # toggle flip back off. Reset it only after the old app has quit (it re-requests access
  # while running). Accessibility lives in the system TCC database, so this needs sudo.
  # An open System Settings window keeps showing the old entry; toggling that stale row
  # gets reverted. Quit it so it reloads the list next time.
  osascript -e 'quit app "System Settings"' 2>/dev/null || true
  echo "Resetting Accessibility permission for $BUNDLE_ID (enter your Mac password)…"
  sudo tccutil reset Accessibility "$BUNDLE_ID" || true
  # Bluetooth (for the mouse battery %) is tied to the signature too; it lives in the
  # per-user TCC database, so no sudo here.
  tccutil reset BluetoothAlways "$BUNDLE_ID" >/dev/null 2>&1 || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$NAME.app"
  cp -R "$APP" ~/Applications/
  open ~/Applications/"$NAME.app"
  echo "Installed to ~/Applications/$NAME.app"
}

# MARK: - Release

release() {
  local bump=patch dry_run=0 arg
  for arg in "$@"; do
    case "$arg" in
      --dry-run) dry_run=1 ;;
      *) bump="$arg" ;;
    esac
  done

  # Fail before building anything, not halfway through a release.
  if [[ $dry_run == 0 ]]; then
    command -v gh >/dev/null || die "GitHub CLI not found — brew install gh && gh auth login"
    gh auth status >/dev/null 2>&1 || die "not logged in to GitHub — run: gh auth login"
    [[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || die "switch to the main branch first"
    [[ -z "$(git status --porcelain)" ]] || die "commit or stash your changes first — the release must match a commit"
    git fetch --quiet --tags origin || die "could not reach GitHub to check existing versions"
  fi

  local current version
  current="$(latest_version)"
  version="$(next_version "$current" "$bump")"
  local tag="v$version" dmg="build/$NAME-$version.dmg"
  git rev-parse -q --verify "refs/tags/$tag" >/dev/null && die "version $version already exists (tag $tag)"
  # Version numbers only go up: an explicit X.Y.Z must be above the latest release.
  [[ "$(printf '%s\n%s\n' "$current" "$version" | sort -V | tail -1)" == "$version" && "$version" != "$current" ]] \
    || die "version $version is not above the latest release $current"

  local notes_body
  notes_body="$(unreleased_notes)"
  [[ -n "$notes_body" ]] || die "nothing under \"$UNRELEASED\" in CHANGELOG.md — write what changed first"

  echo "==> Releasing $NAME $current -> $version"
  # Build number = commit count of the release commit made below.
  VERSION="$version" UNIVERSAL=1 BUILD_NUMBER="$(( $(git rev-list --count HEAD) + 1 ))" build_app

  local assets=("$dmg")
  if command -v zig >/dev/null; then
    echo "==> Building the Windows exe"
    VERSION="$version" ./windows/build.sh
    local exe="build/$NAME-$version-windows-x64.exe"
    cp "windows/dist/$NAME.exe" "$exe"
    assets+=("$exe")
  else
    echo "==> Zig not installed: skipping the Windows exe (brew install zig to include it)"
  fi

  # DMG: the app plus a shortcut to /Applications to drag it onto.
  echo "==> Packing $dmg"
  STAGE="$(mktemp -d)"
  NOTES="$(mktemp)"
  trap 'rm -rf "$STAGE" "$NOTES"' EXIT
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  rm -f "$dmg"
  hdiutil create -quiet -volname "$NAME $version" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$dmg"
  hdiutil verify -quiet "$dmg"
  echo "    $(du -h "$dmg" | cut -f1)  $dmg"

  cat > "$NOTES" <<EOF
## Cài đặt

**macOS 13 trở lên, Apple silicon và Intel**

1. Mở \`$NAME-$version.dmg\`, kéo **$NAME** vào **Applications**.
2. Mở lần đầu: app chưa được Apple công chứng nên macOS sẽ chặn. Vào **System Settings → Privacy & Security**, kéo xuống, bấm **Open Anyway**.
3. Cấp quyền **Accessibility** khi app hỏi (System Settings → Privacy & Security → Accessibility → bật $NAME).

Cập nhật từ bản cũ: phải bật lại quyền Accessibility, vì mỗi bản được ký riêng nên macOS coi là một app mới.

**Windows 10 / 11**: tải \`$NAME-$version-windows-x64.exe\` và chạy. Nếu Defender hoặc SmartScreen chặn, xem [hướng dẫn](https://github.com/chillboizz/SmoothWheel/blob/main/windows/README.md#defender--smartscreen).

## Thay đổi

$notes_body
EOF

  if [[ $dry_run == 1 ]]; then
    echo "==> Dry run: built ${assets[*]}"
    echo "    nothing changed in CHANGELOG.md, nothing tagged, pushed or published."
    echo "    Release notes would be:"
    echo "----------------------------------------------------------------------"
    cat "$NOTES"
    echo "----------------------------------------------------------------------"
    return
  fi

  # The "Chưa phát hành" section becomes this version's; a fresh empty one goes on top.
  echo "==> Recording $version in CHANGELOG.md"
  awk -v head="$UNRELEASED" -v ver="## [$version] – $(date +%Y-%m-%d)" '
    $0 == head { print; print ""; print ver; next }
    { print }
  ' CHANGELOG.md > CHANGELOG.md.tmp && mv CHANGELOG.md.tmp CHANGELOG.md
  git add CHANGELOG.md
  git commit --quiet -m "Release $NAME $version"

  echo "==> Tagging $tag and pushing"
  git tag -a "$tag" -m "$NAME $version"
  git push origin main
  git push origin "$tag"

  echo "==> Publishing the GitHub release"
  gh release create "$tag" "${assets[@]}" --title "$NAME $version" --notes-file "$NOTES"

  echo "==> Done: $(gh release view "$tag" --json url -q .url)"
}

# MARK: - Main

case "${1:-}" in
  "")      build_app ;;
  install) build_app; install_app ;;
  release) shift; release "$@" ;;
  *)       die "unknown command '$1' — use: ./build.sh [install | release [patch|minor|major|X.Y.Z] [--dry-run]]" ;;
esac
