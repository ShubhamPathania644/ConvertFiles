#!/bin/zsh
# Builds ConvertFiles.app (release) with LibreOffice embedded.
#   Scripts/build_app.sh            ad-hoc signed, for running on this Mac
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" Scripts/build_app.sh
#                                   signed with hardened runtime, ready for notarization
# Options (environment):
#   APP_PATH=…            output path (default build/ConvertFiles.app)
#   LIBREOFFICE_APP=…     LibreOffice.app to embed (default /Applications/LibreOffice.app)
#   BUNDLE_LIBREOFFICE=0  don't embed LibreOffice (smaller app; Excel/PowerPoint→PDF then
#                         need LibreOffice installed separately)
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${APP_PATH:-build/ConvertFiles.app}"
IDENTITY="${SIGN_IDENTITY:--}"

# Builds for this Mac's architecture. (A universal Intel + Apple silicon binary
# needs full Xcode: `swift build -c release --arch arm64 --arch x86_64`.)
swift build -c release
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ConvertFiles" "$APP/Contents/MacOS/ConvertFiles"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Icon: same artwork as the in-app logo.
TMP="$(mktemp -d)"
swiftc -O -parse-as-library Scripts/make_icon.swift Sources/ConvertFiles/DesignSystem/AppIconArtwork.swift \
  -o "$TMP/make_icon"
"$TMP/make_icon" "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$TMP"

if [[ "${BUNDLE_LIBREOFFICE:-1}" != "0" ]]; then
  Scripts/bundle_libreoffice.sh "$APP"
else
  echo "Skipping LibreOffice (BUNDLE_LIBREOFFICE=0)"
fi

# Sign the outer app last; nested code in Contents/Helpers is already signed.
if [[ "$IDENTITY" != "-" ]]; then
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "Built $APP ($(du -sh "$APP" | cut -f1))"
