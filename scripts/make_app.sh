#!/bin/zsh
# Build AIUsageBar.app from the Swift package (no full Xcode needed).
set -e
cd "$(dirname "$0")/.."

swift build -c release

APP="build/AIUsageBar.app"
BIN=".build/release/AIUsageBar"
if [[ ! -x "$BIN" ]]; then
  echo "error: binary not found at $BIN" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/AIUsageBar"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>AIUsageBar</string>
    <key>CFBundleDisplayName</key><string>AI Usage Bar</string>
    <key>CFBundleIdentifier</key><string>com.bering.aiusagebar</string>
    <key>CFBundleVersion</key><string>0.1.0</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleExecutable</key><string>AIUsageBar</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>com.bering.aiusagebar.oauth</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>aiusagebar</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

codesign --force -s - "$APP"
echo "Built: $(pwd)/$APP"

# Install to ~/Applications (ASCII path — the LaunchAgent points there).
INSTALL_DST="$HOME/Applications/AIUsageBar.app"
mkdir -p "$HOME/Applications"
rm -rf "$INSTALL_DST"
cp -R "$APP" "$INSTALL_DST"
echo "Installed: $INSTALL_DST"
if pgrep -x AIUsageBar >/dev/null; then
  echo "note: AIUsageBar is running; restart it manually to pick up the new build"
fi
