#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="TouchGuard"
APP_DIR="$ROOT/build/$APP_NAME.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
ICONSET="$ROOT/build/AppIcon.iconset"

echo "==> Cleaning previous build..."
rm -rf "$APP_DIR" "$ICONSET"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "==> Generating monochrome black & white app icons..."
swiftc -framework AppKit -framework CoreGraphics -framework Foundation "$ROOT/scripts/generate_icon.swift" -o "$ROOT/build/generate_icon"
"$ROOT/build/generate_icon" "$RESOURCES_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIconDark.png"
"$ROOT/build/generate_icon" "$ROOT/build/AppIconLight.icns" "$RESOURCES_DIR/AppIconLight.png" --light
rm -rf "$ROOT/build/generate_icon" "$ROOT/build/AppIconLight.icns" "$ROOT/build/test.icns" "$ROOT/build/preview.icns" "$ROOT/build/bw_dark.icns" "$ROOT/build/bw_light.icns"

# Optional native macOS 26/27 adaptive Assets.car (Default/Dark/Clear/Tinted) when Xcode actool is available
ASSET_ICON_KEY=""
if xcrun actool --version >/dev/null 2>&1 && [[ -d "$ROOT/TouchGuard.icon" ]]; then
  echo "==> Compiling TouchGuard.icon into adaptive Assets.car..."
  xcrun actool "$ROOT/TouchGuard.icon" \
    --compile "$RESOURCES_DIR" \
    --platform macosx \
    --minimum-deployment-target 26.0 \
    --app-icon TouchGuard \
    --output-partial-info-plist /dev/null
  ASSET_ICON_KEY="    <key>CFBundleIconName</key>
    <string>TouchGuard</string>"
else
  echo "==> Note: Xcode actool not installed; using B&W AppIcon.icns + live adaptive Dock icon."
fi

echo "==> Compiling $APP_NAME..."
swiftc \
  -O \
  -swift-version 5 \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI \
  -framework AppKit \
  -framework Foundation \
  -framework IOKit \
  -framework AVFoundation \
  -framework Combine \
  "$ROOT/Sources/MotionSensorManager.swift" \
  "$ROOT/Sources/AlarmSoundManager.swift" \
  "$ROOT/Sources/GuardState.swift" \
  "$ROOT/Sources/ContentView.swift" \
  "$ROOT/Sources/MenuBarView.swift" \
  "$ROOT/Sources/TouchGuardApp.swift" \
  -o "$MACOS_DIR/$APP_NAME"

echo "==> Writing Info.plist..."
cat > "$CONTENTS/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>TouchGuard</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
${ASSET_ICON_KEY}
    <key>CFBundleIdentifier</key>
    <string>com.local.touchguard</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>TouchGuard</string>
    <key>CFBundleDisplayName</key>
    <string>TouchGuard</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
</dict>
</plist>
EOF
plutil -lint "$CONTENTS/Info.plist"

echo "==> Ad-hoc code signing..."
xattr -cr "$APP_DIR" 2>/dev/null || true
codesign --remove-signature "$MACOS_DIR/$APP_NAME" 2>/dev/null || true
codesign --force --sign - --identifier "com.local.touchguard" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "==> Done! Built: $APP_DIR"
