#!/bin/bash
# Builds SnowDesk.app (ad-hoc signed) next to this script.
set -euo pipefail
cd "$(dirname "$0")"

# Universal binary: runs natively on Apple silicon and Intel Macs.
ARCHS="--arch arm64 --arch x86_64"
# Optimise for size and drop dead code: a smaller download that starts faster.
FLAGS="-Xswiftc -Osize -Xlinker -dead_strip"
swift build -c release $ARCHS $FLAGS
BIN="$(swift build -c release $ARCHS $FLAGS --show-bin-path)/SnowDesk"

APP="SnowDesk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ -f Assets/Pets/pets.json ]; then
    mkdir -p "$APP/Contents/Resources/Assets/Pets"
    cp Assets/Pets/pets.json "$APP/Contents/Resources/Assets/Pets/"
fi
cp "$BIN" "$APP/Contents/MacOS/SnowDesk"
strip -x -S "$APP/Contents/MacOS/SnowDesk"      # remove debug symbols (not needed to run)

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>SnowDesk</string>
    <key>CFBundleDisplayName</key><string>SnowDesk</string>
    <key>CFBundleIdentifier</key><string>local.snowdesk.app</string>
    <key>CFBundleExecutable</key><string>SnowDesk</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1.2</string>
    <key>CFBundleVersion</key><string>4</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>SnowDesk listens for the beat of your music so the Christmas lights can flash along. Nothing is recorded or sent anywhere.</string>
</dict>
</plist>
PLIST

# Sign with the stable local identity when it exists, so macOS keeps permissions such as
# Accessibility across rebuilds (an ad-hoc signature changes on every build). Falls back to ad-hoc.
SIGN_KC="$HOME/Library/Keychains/snowdesk-signing.keychain-db"
SIGN_PASS="$HOME/Library/Application Support/SnowDesk/signing/keychain-password"
if [ -f "$SIGN_KC" ] && [ -f "$SIGN_PASS" ] && security unlock-keychain -p "$(cat "$SIGN_PASS")" "$SIGN_KC" 2>/dev/null; then
  codesign --force --deep --keychain "$SIGN_KC" --sign "SnowDesk Local Signing" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi
echo "Built $(pwd)/$APP"

# Shareable zip (ditto keeps the app bundle intact)
mkdir -p dist
rm -f dist/SnowDesk.zip
ditto -c -k --keepParent "$APP" dist/SnowDesk.zip
echo "Zipped $(pwd)/dist/SnowDesk.zip"

# Publish dist/install.sh alongside the ZIP. It pins the exact release archive.
digest=$(shasum -a 256 dist/SnowDesk.zip | awk '{print $1}')
echo "$digest  SnowDesk.zip" > dist/SnowDesk.zip.sha256
sed "s/^EXPECTED=.*/EXPECTED=$digest/" install.sh > dist/install.sh
chmod +x dist/install.sh
