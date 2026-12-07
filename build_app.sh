#!/bin/sh
# Builds a release binary and packages it as a double-clickable NPasswordManager.app bundle.
# (The SwiftPM product is still called PasswordManagerApp; it is renamed as it's copied in.)
# No Xcode is required; this just arranges SwiftPM's release binary into the standard
# Contents/MacOS + Info.plist layout macOS expects for an app bundle.
set -e
cd "$(dirname "$0")"

swift build -c release --product PasswordManagerApp

APP=NPasswordManager.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/PasswordManagerApp "$APP/Contents/MacOS/NPasswordManager"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep -s - "$APP" 2>/dev/null || true

echo "Built $APP — open with: open $APP"
