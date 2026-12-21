#!/bin/bash
# Installs SnowDesk into /Applications.
# Usage: curl -fsSL https://github.com/arvind-m-dev/SnowDesk/releases/latest/download/install.sh | bash
set -euo pipefail

URL="https://github.com/arvind-m-dev/SnowDesk/releases/latest/download/SnowDesk.zip"
DEST="/Applications"

major=$(sw_vers -productVersion | cut -d. -f1)
if [ "$major" -lt 14 ]; then
  echo "SnowDesk needs macOS 14 (Sonoma) or newer. This Mac has $(sw_vers -productVersion)." >&2
  exit 1
fi

# The packaged installer pins the digest at build time. A source checkout
# can also install a release using its published checksum.
EXPECTED=""
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
tmp=$(mktemp -d "$DEST/.snowdesk.XXXXXXXX")
app="$DEST/SnowDesk.app"
backup="$tmp/previous.app"
cleanup() {
  if [ -e "$backup" ]; then
    echo "Previous installation retained at $backup" >&2
  else
    rm -rf "$tmp"
  fi
}
trap cleanup EXIT

echo "Downloading SnowDesk..."
curl -fsSL "$URL" -o "$tmp/SnowDesk.zip"
if [ -z "$EXPECTED" ]; then
  EXPECTED=$(curl -fsSL "$URL.sha256" | awk 'NR==1 {print $1}')
fi
actual=$(shasum -a 256 "$tmp/SnowDesk.zip" | awk '{print $1}')
if [ "$actual" != "$EXPECTED" ]; then
  echo "SnowDesk checksum mismatch. Your installation is unchanged." >&2
  exit 1
fi
mkdir "$tmp/stage"
ditto -x -k "$tmp/SnowDesk.zip" "$tmp/stage"
new="$tmp/stage/SnowDesk.app"
[ -d "$new" ] && [ ! -L "$new" ] && [ -x "$new/Contents/MacOS/SnowDesk" ] || exit 1
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$new/Contents/Info.plist")" = local.snowdesk.app ] || exit 1
codesign --verify --deep --strict "$new"
if [ -e "$app" ]; then
  [ ! -L "$app" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" = local.snowdesk.app ] || exit 1
  mv "$app" "$backup"
fi
if ! mv "$new" "$app"; then
  if [ -e "$backup" ]; then mv "$backup" "$app"; fi
  exit 1
fi
pkill -x SnowDesk 2>/dev/null || true
if ! open "$app"; then
  mv "$app" "$tmp/failed.app"
  if [ -e "$backup" ]; then
    mv "$backup" "$app"
    open "$app" || true
  fi
  exit 1
fi
if [ -e "$backup" ]; then rm -rf "$backup"; fi
echo "Installed to $app"
