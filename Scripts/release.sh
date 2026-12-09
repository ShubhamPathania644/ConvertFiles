#!/bin/zsh
# Publishes a GitHub release of ConvertFiles.
#
#   Scripts/release.sh 1.2.0
#
# Steps: checks the working tree → sets the version in Resources/Info.plist →
# runs the tests → builds build/ConvertFiles.app (with LibreOffice) → zips it as
# build/ConvertFiles.zip → commits the version, tags v<version>, pushes → creates
# the GitHub release with ConvertFiles.zip attached and marks it Latest.
#
# The README's install command downloads
#   https://github.com/<owner>/<repo>/releases/latest/download/ConvertFiles.zip
# so the asset name must stay ConvertFiles.zip.
#
# Release notes: docs/release-notes/v<version>.md if it exists, otherwise
# GitHub's generated notes. Set SIGN_IDENTITY to sign with a Developer ID
# (see README); otherwise the app is ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
if [[ ! "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
  echo "usage: Scripts/release.sh <major.minor.patch>   e.g. Scripts/release.sh 1.2.0" >&2
  exit 1
fi
TAG="v$VERSION"

# Preconditions
command -v gh >/dev/null || { echo "error: GitHub CLI (gh) is required: brew install gh" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "error: run 'gh auth login' first" >&2; exit 1; }
[[ "$(git branch --show-current)" == "main" ]] || { echo "error: release from the main branch" >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "error: commit or stash your changes first" >&2; exit 1; }
git fetch --quiet --tags origin
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "error: $TAG already exists" >&2; exit 1
fi
[[ "$(git rev-parse HEAD)" == "$(git rev-parse @{u})" ]] || { echo "error: main isn't in sync with origin/main" >&2; exit 1; }

# Version: CFBundleShortVersionString = VERSION, CFBundleVersion = previous + 1
BUILD=$(( $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist) + 1 ))
plutil -replace CFBundleShortVersionString -string "$VERSION" Resources/Info.plist
plutil -replace CFBundleVersion -string "$BUILD" Resources/Info.plist
echo "==> ConvertFiles $VERSION (build $BUILD)"

restore() { git checkout -- Resources/Info.plist 2>/dev/null || true; }
trap restore ERR INT

echo "==> Tests"
Scripts/test.sh 2>&1 | tail -1 | tee /dev/stderr | grep -q "passed" || { echo "error: tests failed" >&2; restore; exit 1; }

echo "==> Build"
Scripts/build_app.sh
[[ -d build/ConvertFiles.app/Contents/Helpers/LibreOffice.app ]] || {
  echo "error: the release must include LibreOffice (install it, or set LIBREOFFICE_APP)" >&2; restore; exit 1; }

echo "==> Package"
rm -f build/ConvertFiles.zip
ditto -c -k --sequesterRsrc --keepParent build/ConvertFiles.app build/ConvertFiles.zip
SHA=$(shasum -a 256 build/ConvertFiles.zip | cut -d' ' -f1)
SIZE=$(du -h build/ConvertFiles.zip | cut -f1 | tr -d ' ')
echo "    build/ConvertFiles.zip  $SIZE  sha256 $SHA"

echo "==> Tag and push"
git add Resources/Info.plist
git commit --quiet -m "Release $TAG"
trap - ERR INT
git tag -a "$TAG" -m "ConvertFiles $VERSION"
git push --quiet origin main "$TAG"

echo "==> GitHub release"
NOTES="$(mktemp)"
if [[ -f "docs/release-notes/$TAG.md" ]]; then
  cat "docs/release-notes/$TAG.md" > "$NOTES"
fi
REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner)
LIBREOFFICE_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" \
  build/ConvertFiles.app/Contents/Helpers/LibreOffice.app/Contents/Info.plist)
cat >> "$NOTES" <<EOF

### Install

Paste in Terminal:

\`\`\`sh
curl -fsSL https://github.com/$REPO/releases/latest/download/ConvertFiles.zip -o /tmp/ConvertFiles.zip && rm -rf /Applications/ConvertFiles.app && ditto -xk /tmp/ConvertFiles.zip /Applications && rm /tmp/ConvertFiles.zip && open /Applications/ConvertFiles.app
\`\`\`

Or download **ConvertFiles.zip** below. See the [README](https://github.com/$REPO#install) for details.

| | |
|---|---|
| Requires | macOS 14 or later, Apple silicon |
| Includes | LibreOffice $LIBREOFFICE_VERSION (MPL 2.0), trimmed and running in the background |
| Size | $SIZE (zip) |
| SHA-256 | \`$SHA\` |
EOF
NOTE_ARGS=(--notes-file "$NOTES")
[[ -f "docs/release-notes/$TAG.md" ]] || NOTE_ARGS+=(--generate-notes)
gh release create "$TAG" build/ConvertFiles.zip --title "ConvertFiles $VERSION" --latest "${NOTE_ARGS[@]}"
rm -f "$NOTES"
echo "==> Released $TAG: https://github.com/$REPO/releases/tag/$TAG"
