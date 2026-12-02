#!/bin/zsh
# Builds DiskPulse.app. Usage: ./build-app.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release -Xswiftc -warnings-as-errors

APP="build/DiskPulse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/DiskPulse "$APP/Contents/MacOS/DiskPulse"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature: enough to run on your own Mac (no Apple Developer account needed).
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x DiskPulse 2>/dev/null || true
  rm -rf /Applications/DiskPulse.app
  cp -R "$APP" /Applications/
  open /Applications/DiskPulse.app
  echo "Installed to /Applications and launched."
fi
