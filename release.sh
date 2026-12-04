#!/bin/bash
# Build, Developer ID sign, notarize, and staple MacFocus for distribution,
# producing MacFocus.zip and appcast.xml, both to attach to a GitHub Release.
# Installed copies (1.4+) poll /releases/latest/download/appcast.xml, so an
# update reaches them as soon as the release is published as Latest.
#
# Prerequisites (one-time — see RELEASING.md):
#   1. A "Developer ID Application" certificate in your keychain.
#   2. A stored notarytool credential profile named $NOTARY_PROFILE:
#        xcrun notarytool store-credentials FocusBrowserNotary \
#          --apple-id you@example.com --team-id XXXXXXXXXX --password <app-specific-pw>
#   3. The Sparkle Ed25519 private key in the login keychain (shared with Thrum;
#      its public half is SUPublicEDKey in Resources/Info.plist). Back it up:
#        build/sparkle-tools/*/generate_keys -x sparkle-key.txt
#
# Optional release notes for the update dialog: notes/<version>.html
set -euo pipefail
cd "$(dirname "$0")"
source ./sign.sh

REPO="jeffehobbs/MacFocus"
SPARKLE_VERSION="2.9.4"

NOTARY_PROFILE="${NOTARY_PROFILE:-FocusBrowserNotary}"
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/{print $2; exit}')}"

if [ -z "${SIGN_ID:-}" ]; then
  cat <<'MSG'
ERROR: No "Developer ID Application" certificate found in your keychain.
Create one, then re-run:
  • Xcode ▸ Settings ▸ Accounts ▸ (your Apple ID) ▸ Manage Certificates…
    ▸ click + ▸ "Developer ID Application"
  • or https://developer.apple.com/account/resources/certificates/list
MSG
  exit 1
fi
echo "▸ Signing identity: $SIGN_ID"

echo "▸ Generating project + building Release…"
xcodegen generate
xcodebuild -project MacFocus.xcodeproj -scheme MacFocus -configuration Release \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build | tail -5

APP="build/Build/Products/Release/MacFocus.app"

echo "▸ Signing with hardened runtime + secure timestamp…"
sign_app "$APP" "$SIGN_ID" --options runtime --timestamp
codesign --verify --strict --deep --verbose=2 "$APP"

ZIP="MacFocus.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "▸ Submitting to Apple notary service (this can take a minute)…"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait

echo "▸ Stapling ticket…"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

# Re-zip the stapled app so the ticket travels with the download.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
spctl -a -vvv --type exec "$APP" 2>&1 | sed 's/^/    /' || true

# Sparkle's command-line tools aren't in the Swift package; fetch them once.
TOOLS="build/sparkle-tools/$SPARKLE_VERSION"
if [ ! -x "$TOOLS/generate_appcast" ]; then
  echo "▸ Fetching Sparkle ${SPARKLE_VERSION} tools…"
  mkdir -p "$TOOLS"
  curl -sSfL "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz" \
    | tar -xJf - -C "$TOOLS" --strip-components 2 ./bin
fi

VER="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"

# Built from a directory holding only this release's zip: generate_appcast
# stamps every archive it finds with the one --download-url-prefix below.
echo "▸ Generating appcast for ${VER}…"
STAGE="$(mktemp -d)"
cp "$ZIP" "$STAGE/"
[ -f "notes/$VER.html" ] && cp "notes/$VER.html" "$STAGE/MacFocus.html"
# The private key comes from the login keychain; macOS may ask to allow it.
"$TOOLS/generate_appcast" \
  --download-url-prefix "https://github.com/$REPO/releases/download/v$VER/" \
  --full-release-notes-url "https://github.com/$REPO/releases/tag/v$VER" \
  --link "https://github.com/$REPO" \
  -o appcast.xml "$STAGE"
rm -rf "$STAGE"

# Installed copies reject an unsigned archive, so an unsigned feed would quietly
# update nobody.
if ! grep -q 'sparkle:edSignature' appcast.xml; then
  echo "ERROR: appcast.xml has no EdDSA signature. Is the Sparkle key in the keychain?" >&2
  exit 1
fi

echo "▸ Done: $ZIP + appcast.xml — notarized, stapled, signed. Publish with:"
echo "    gh release create v$VER MacFocus.zip appcast.xml --title \"MacFocus $VER\" --notes-file <notes>"
