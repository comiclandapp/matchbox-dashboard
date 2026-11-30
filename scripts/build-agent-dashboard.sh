#!/bin/zsh
# Mac-only build for the agent desk fork; the tablet app only needs rebuilding when android/ changes.
set -euo pipefail
ROOT="${0:A:h:h}"
APP="$ROOT/build/Agent Dashboard.app"
# Versioning follows the iOS app: a marketing version from VERSION and a
# timestamp build number, displayed as v1.0 (202611281434).
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
BUILD_NUMBER="$(date +%Y%m%d%H%M)"
[[ -n "$VERSION" ]] || { echo "✗ VERSION is empty."; exit 1; }
echo "▸ Version v$VERSION ($BUILD_NUMBER)"

echo "▸ Building the tablet APK…"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
echo "sdk.dir=$SDK" > "$ROOT/android/local.properties"
# AGP 8.2 needs JDK 17–21; a newer default (JDK 27 here) fails on android-34's jlink step.
JDK="${JAVA_HOME_17:-/opt/homebrew/opt/openjdk@17}"
if [[ -d "$JDK" ]]; then
  export JAVA_HOME="$JDK"
else
  for candidate in "$HOME/Library/Java/JavaVirtualMachines/jbr-21."*/Contents/Home(N); do
    export JAVA_HOME="$candidate"
    break
  done
fi
[[ -n "${JAVA_HOME:-}" ]] || { echo "✗ Set JAVA_HOME to a JDK 17–21 to build the tablet APK."; exit 1; }
# gradlew ships without the executable bit in this checkout.
( cd "$ROOT/android" && ANDROID_HOME="$SDK" bash gradlew --quiet assembleDebug )
cp "$ROOT/android/app/build/outputs/apk/debug/app-debug.apk" "$ROOT/build/MatchboxDashboard.apk"

echo "▸ Building the Mac app…"
swift build --package-path "$ROOT/mac" -c release
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Replace the inode instead of truncating a signed executable that may still be running.
cp "$ROOT/mac/.build/release/Plinth" "$APP/Contents/MacOS/.Agent Dashboard.new"
mv -f "$APP/Contents/MacOS/.Agent Dashboard.new" "$APP/Contents/MacOS/Agent Dashboard"
rsync -a --delete "$ROOT/web/" "$APP/Contents/Resources/web/"
# Without this the Mac's "Install App on Tablet" reports "Tablet APK not bundled with this build".
cp "$ROOT/build/MatchboxDashboard.apk" "$APP/Contents/Resources/MatchboxDashboard.apk"
cp "$ROOT/mac/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/tools"
cp "$ROOT/scripts/agent-report.py" "$APP/Contents/Resources/tools/agent-report.py"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ComicLand Workspace</string>
<key>CFBundleIdentifier</key><string>com.plinth.agents.mac</string>
<key>CFBundleExecutable</key><string>Agent Dashboard</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Serves your local agent dashboard to your tablet.</string>
<key>NSBonjourServices</key><array><string>_plinth._tcp</string></array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "Built $APP"
# The login item and the in-app updater both live in /Applications, so keep that
# copy in step with every build — otherwise a rebuild serves stale web/ and code.
INSTALLED="/Applications/Agent Dashboard.app"
if [[ -d "$INSTALLED" ]] || [[ -w /Applications ]]; then
  echo "▸ Installing to $INSTALLED…"
  # A running copy keeps the old inode, so stop it before swapping the bundle.
  pkill -TERM -f "$INSTALLED/Contents/MacOS/" 2>/dev/null && sleep 1
  rm -rf "$INSTALLED"
  ditto "$APP" "$INSTALLED"
fi
if [[ "${1:-}" == "--open" ]]; then
  open "${INSTALLED}" --args --open-manager 2>/dev/null || open "$APP" --args --open-manager
fi
