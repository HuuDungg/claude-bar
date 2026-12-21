#!/bin/bash
# Build, đóng gói thành "Claude Bar.app" trong Applications và đăng ký tự chạy khi đăng nhập.
# Chạy lại script này để cập nhật. Gỡ cài đặt: ./install.sh --uninstall
set -e
cd "$(dirname "$0")"

LABEL="local.claude-bar"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
if [ -w /Applications ]; then DEST=/Applications; else DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
APP="$DEST/Claude Bar.app"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x claude-bar 2>/dev/null || true

if [ "$1" = "--uninstall" ]; then
  rm -rf "$APP" "$PLIST"
  echo "Đã gỡ Claude Bar."
  exit 0
fi

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/claude-bar "$APP/Contents/MacOS/claude-bar"
ICONSET="$(mktemp -d)/AppIcon.iconset"
.build/release/claude-bar --app-icon "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Claude Bar</string>
<key>CFBundleDisplayName</key><string>Claude Bar</string>
<key>CFBundleIdentifier</key><string>$LABEL</string>
<key>CFBundleExecutable</key><string>claude-bar</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>12.0</string>
</dict></plist>
PL
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

mkdir -p "$HOME/Library/LaunchAgents"
# KeepAlive chỉ khi app crash; bấm Quit (thoát bình thường) thì không tự bật lại.
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>$APP/Contents/MacOS/claude-bar</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
</dict></plist>
PL
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo "Đã cài: $APP"
echo "Tự chạy khi đăng nhập. Cấu hình: ~/.config/claude-bar/config.json"
