#!/bin/zsh
# Builds "Echo Volume.app" into ./build (add --install to copy it into /Applications)
set -e
cd "$(dirname "$0")"
ROOT=$PWD
[ -d server/node_modules ] || (cd server && npm ci --omit=dev)
(cd server && node patch-proxy.js)
(cd app && swift build -c release)
APP="$ROOT/build/Echo Volume.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/server"
cp app/.build/release/EchoVolume "$APP/Contents/MacOS/EchoVolume"
cp server/server.js server/package.json server/patch-proxy.js "$APP/Contents/Resources/server/"
cp -R server/node_modules "$APP/Contents/Resources/server/"
if [ ! -f build/AppIcon.icns ]; then
  swift tools/icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Echo Volume</string>
  <key>CFBundleDisplayName</key><string>Echo Volume</string>
  <key>CFBundleIdentifier</key><string>dev.kevyn.echovolume</string>
  <key>CFBundleExecutable</key><string>EchoVolume</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Pra pausar e pular o Spotify quando ele está tocando na Alexa.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
xattr -cr "$APP"
# Signing: uses a local self-signed identity if present (set SIGN_IDENTITY, default "Kevyn Dev"),
# which keeps macOS privacy permissions across rebuilds. Falls back to ad-hoc signing.
SIGN_ID="${SIGN_IDENTITY:-Kevyn Dev}"
if security find-identity -p codesigning 2>/dev/null | grep -q "$SIGN_ID"; then
  codesign --force --deep -s "$SIGN_ID" "$APP"
else
  codesign --force --deep -s - -r='designated => identifier "dev.kevyn.echovolume"' "$APP"
fi

# Optional: ./build.sh --install copies the app into /Applications (quits the running copy first)
if [[ "$1" == "--install" ]]; then
  pkill -x EchoVolume 2>/dev/null || true
  pkill -f "Echo Volume.app/Contents/Resources/server/server.js" 2>/dev/null || true
  sleep 0.5
  rm -rf "/Applications/Echo Volume.app"
  cp -R "$APP" "/Applications/Echo Volume.app"
  echo "installed: /Applications/Echo Volume.app"
else
  echo "built: $APP"
  echo "run ./build.sh --install to copy it into /Applications"
fi
