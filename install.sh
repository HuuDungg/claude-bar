#!/bin/bash
# Build, chép vào ~/.local/bin và đăng ký tự chạy khi đăng nhập.
set -e
cd "$(dirname "$0")"
swift build -c release
mkdir -p ~/.local/bin
cp .build/release/claude-bar ~/.local/bin/claude-bar
PLIST=~/Library/LaunchAgents/local.claude-bar.plist
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.claude-bar</string>
<key>ProgramArguments</key><array><string>$HOME/.local/bin/claude-bar</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
</dict></plist>
PL
launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"
echo "Đã cài. Cấu hình: ~/.config/claude-bar/config.json"
