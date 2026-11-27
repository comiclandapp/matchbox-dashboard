#!/bin/zsh
# Mac-only build for the agent desk fork; the existing tablet WebView needs no update.
set -euo pipefail
ROOT="${0:A:h:h}"
APP="$ROOT/build/Matchbox Agent Dashboard.app"
swift build --package-path "$ROOT/mac" -c release
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Replace the inode instead of truncating a signed executable that may still be running.
cp "$ROOT/mac/.build/release/Plinth" "$APP/Contents/MacOS/.Matchbox Agent Dashboard.new"
mv -f "$APP/Contents/MacOS/.Matchbox Agent Dashboard.new" "$APP/Contents/MacOS/Matchbox Agent Dashboard"
rsync -a --delete "$ROOT/web/" "$APP/Contents/Resources/web/"
mkdir -p "$APP/Contents/Resources/tools"
cp "$ROOT/scripts/agent-report.py" "$APP/Contents/Resources/tools/agent-report.py"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Matchbox Agent Dashboard</string>
<key>CFBundleIdentifier</key><string>com.plinth.agents.mac</string>
<key>CFBundleExecutable</key><string>Matchbox Agent Dashboard</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.3.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Serves your local agent dashboard to your tablet.</string>
<key>NSBonjourServices</key><array><string>_plinth._tcp</string></array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "Built $APP"
if [[ "${1:-}" == "--open" ]]; then
  open "$APP" --args --open-manager
fi
