#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="TouchGuard"
VERSION="1.0"
ARCH="arm64"
APP_DIR="$ROOT/build/$APP_NAME.app"
STAGE_DIR="$ROOT/build/dmg_stage"
DMG_PATH="$ROOT/build/$APP_NAME-$VERSION-$ARCH.dmg"

if [[ ! -d "$APP_DIR" ]]; then
  echo "==> App bundle not found; running scripts/build.sh first..."
  zsh "$ROOT/scripts/build.sh"
fi

echo "==> Verifying app signature..."
codesign --verify --deep --strict "$APP_DIR"

echo "==> Preparing DMG staging folder..."
rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"
ditto --noextattr --norsrc "$APP_DIR" "$STAGE_DIR/$APP_NAME.app"
xattr -cr "$STAGE_DIR/$APP_NAME.app" 2>/dev/null || true
codesign --verify --deep --strict "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/HOW TO INSTALL.txt" << 'EOF'
TouchGuard Installation
=======================

1. Drag TouchGuard.app into the Applications folder.
2. Open TouchGuard from Applications (or Spotlight).

If macOS says the app "is damaged" or "cannot verify the developer":
Because this open-source app is not notarized with a paid Apple Developer ID,
macOS adds a download quarantine flag to it. To remove the flag and open it:

Option A (Terminal - fastest):
  xattr -cr /Applications/TouchGuard.app

Option B (System Settings):
  Try opening TouchGuard once, then go to:
  System Settings -> Privacy & Security -> scroll down -> click "Open Anyway".

Note: Make sure you downloaded TouchGuard-1.0-arm64.dmg using GitHub's
"Download raw file" button (not "Save Link As..."). File size should be ~1 MB.

Requirements:
- Apple Silicon MacBook (M1/M2/M3/M4/M5+) with internal accelerometer
- macOS 14.0 or later
EOF

echo "==> Creating compressed DMG (HFS+ for broad compatibility)..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE_DIR" \
  -fs HFS+ \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

echo "==> Cleaning staging folder..."
rm -rf "$STAGE_DIR"

echo "==> Verifying DMG integrity..."
hdiutil verify "$DMG_PATH"

echo "==> Verifying signed app inside DMG..."
MNT_DIR="/tmp/touchguard_dmg_verify_$$"
mkdir -p "$MNT_DIR"
hdiutil attach -readonly -nobrowse -mountpoint "$MNT_DIR" "$DMG_PATH" >/dev/null
codesign --verify --deep --strict "$MNT_DIR/$APP_NAME.app"
hdiutil detach "$MNT_DIR" >/dev/null
rmdir "$MNT_DIR"

echo "==> SHA-256 Checksum:"
shasum -a 256 "$DMG_PATH"

echo "==> Done! DMG ready at: $DMG_PATH"
