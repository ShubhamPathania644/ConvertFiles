#!/bin/zsh
# Embeds a trimmed, Dock-hidden copy of LibreOffice in ConvertFiles.app.
#
#   Scripts/bundle_libreoffice.sh <ConvertFiles.app> [LibreOffice.app]
#
# Source: the second argument, $LIBREOFFICE_APP, or /Applications/LibreOffice.app.
# Signing identity: $SIGN_IDENTITY (Developer ID) or ad-hoc ("-").
#
# What changes in the copy:
#   - Parts that headless PDF export never uses are removed: help, gallery, spelling
#     dictionaries, templates, wizards, PDF import, Java, the Python runtime, and
#     extra icon themes (about 330 MB).
#   - Info.plist: LSUIElement = YES so it never shows in the Dock; document types are
#     removed so Finder doesn't offer it in "Open With"; its own bundle identifier.
#   - It is re-signed (the edits invalidate the upstream signature) with the
#     hardened runtime and Scripts/libreoffice.entitlements.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="$1"
SRC="${2:-${LIBREOFFICE_APP:-/Applications/LibreOffice.app}}"
DEST="$APP/Contents/Helpers/LibreOffice.app"
IDENTITY="${SIGN_IDENTITY:--}"

if [[ ! -x "$SRC/Contents/MacOS/soffice" ]]; then
  echo "error: LibreOffice not found at $SRC" >&2
  echo "Install it from https://www.libreoffice.org/download/ or set LIBREOFFICE_APP." >&2
  exit 1
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$SRC/Contents/Info.plist")
echo "Embedding LibreOffice $VERSION from $SRC"
rm -rf "$DEST"
mkdir -p "$APP/Contents/Helpers"
ditto "$SRC" "$DEST"
xattr -cr "$DEST"

# Trim components that headless conversion doesn't load.
R="$DEST/Contents/Resources"
rm -rf "$R/help" "$R/gallery" "$R/template" "$R/java" "$R/extensions"/* \
       "$DEST/Contents/Frameworks/LibreOfficePython.framework" \
       "$DEST/Contents/Frameworks/libpyuno.dylib" "$DEST/Contents/Frameworks/libpythonloaderlo.dylib" \
       "$R/Scripts/python" "$R/wizards" "$R/xpdfimport"
# Keep only the default icon theme (Colibre); the others are UI-only.
find "$R/config" -name 'images_*.zip' ! -name 'images_colibre.zip' -delete

# Hide from the Dock and from Finder's "Open With".
PLIST="$DEST/Contents/Info.plist"
HOST_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" Resources/Info.plist)
plutil -replace LSUIElement -bool YES "$PLIST"
plutil -replace CFBundleIdentifier -string "$HOST_ID.libreoffice" "$PLIST"
for key in CFBundleDocumentTypes UTExportedTypeDeclarations UTImportedTypeDeclarations CFBundleURLTypes NSServices; do
  plutil -remove "$key" "$PLIST" 2>/dev/null || true
done

# Licence and source notices (MPL 2.0 and third-party components).
NOTICES="$APP/Contents/Resources/Acknowledgements/LibreOffice"
mkdir -p "$NOTICES"
for f in LICENSE LICENSE.html NOTICE CREDITS.fodt; do
  [[ -e "$R/$f" ]] && cp "$R/$f" "$NOTICES/"
done
cat > "$NOTICES/README.txt" <<EOF
ConvertFiles includes LibreOffice $VERSION (https://www.libreoffice.org), used to
convert Word, Excel, and PowerPoint files to PDF.

LibreOffice is made available by The Document Foundation under the Mozilla Public
License v2.0 (see LICENSE). Some components are under other licences listed in
LICENSE and NOTICE. This copy is the official macOS release with unused components
(help, gallery, dictionaries, templates, wizards, PDF import, Java, Python,
and extra icon themes) removed and its
Info.plist changed so it runs in the background. No source code was modified.

The source code for this version is available at:
https://download.documentfoundation.org/libreoffice/src/
EOF

# Re-sign. --deep signs every nested library and framework with the same settings.
SIGN_ARGS=(--force --deep --options runtime --entitlements Scripts/libreoffice.entitlements --sign "$IDENTITY")
[[ "$IDENTITY" != "-" ]] && SIGN_ARGS+=(--timestamp)
codesign "${SIGN_ARGS[@]}" "$DEST"
codesign --verify --deep --strict "$DEST"

# Smoke test: it starts.
"$DEST/Contents/MacOS/soffice" --version >/dev/null
echo "Embedded LibreOffice: $(du -sh "$DEST" | cut -f1)"
