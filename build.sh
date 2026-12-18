#!/bin/zsh
# Builds MacFrameGen.app (Apple Silicon, macOS 26+). Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/MacFrameGen.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Syphon output to OBS: used when Syphon.framework is found (SYPHON_DIR, default: build/Syphon, which
# scripts/fetch-syphon.sh builds from source). Without it the app builds with no Syphon output.
SYPHON_DIR="${SYPHON_DIR:-$PWD/build/Syphon}"
SYPHON_FLAGS=()
if [ -d "$SYPHON_DIR/Syphon.framework" ]; then
  SYPHON_FLAGS=(-F "$SYPHON_DIR" -framework Syphon -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
  echo "Syphon: $SYPHON_DIR/Syphon.framework"
else
  echo "Syphon: not found in $SYPHON_DIR, building without the Syphon output"
fi

swiftc -O -swift-version 5 -parse-as-library \
  -target arm64-apple-macos26.0 \
  ${SYPHON_FLAGS[@]+"${SYPHON_FLAGS[@]}"} \
  Sources/*.swift \
  -o "$APP/Contents/MacOS/MacFrameGen"

if [ ${#SYPHON_FLAGS[@]} -gt 0 ]; then
  mkdir -p "$APP/Contents/Frameworks"
  ditto "$SYPHON_DIR/Syphon.framework" "$APP/Contents/Frameworks/Syphon.framework"
  codesign --force --sign - "$APP/Contents/Frameworks/Syphon.framework"
  if [ -f "$SYPHON_DIR/Syphon-License.txt" ]; then cp "$SYPHON_DIR/Syphon-License.txt" "$APP/Contents/Resources/"; fi
fi

cp Info.plist "$APP/Contents/Info.plist"
# Version from VERSION; build number = commit count, so every commit gets a higher one.
VERSION=$(tr -d '[:space:]' < VERSION)
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 0)
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
  -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# A fixed designated requirement keeps the app's identity stable across rebuilds, so macOS
# remembers the Camera/Microphone permission instead of treating each build as a new app.
codesign --force --sign - -r='designated => identifier "local.macframegen"' "$APP"
echo "Built $PWD/$APP ($VERSION, build $BUILD)"
