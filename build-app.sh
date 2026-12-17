#!/bin/sh
# Builds wsfx-peek.app (screen recording permission sticks to a signed .app, not to a bare binary).
# usage: ./build-app.sh [signing identity]   (default: first Apple Development identity)
set -e
cd "$(dirname "$0")"
swift build -c release
app=build/wsfx-peek.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/wsfx-peek "$app/Contents/MacOS/"
cp Resources/shadow-*.png Resources/shadow.json "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.0bkoi.wsfx.peek</string>
  <key>CFBundleName</key><string>wsfx-peek</string>
  <key>CFBundleExecutable</key><string>wsfx-peek</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
P
id=${1:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -n1)}
codesign --force --sign "${id:--}" "$app"
echo "built $app (signed with ${id:-ad-hoc})"
