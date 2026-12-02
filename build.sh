#!/bin/bash
# Build MacFocus.app into ./build and (optionally) install to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

echo "▸ Generating Xcode project…"
xcodegen generate

echo "▸ Building…"
xcodebuild \
  -project MacFocus.xcodeproj \
  -scheme MacFocus \
  -configuration Release \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=YES \
  build | tail -20

APP="build/Build/Products/Release/MacFocus.app"

# Sign with a real Developer ID when one is available: a stable identity keeps
# the app's designated requirement constant across rebuilds, so the login item
# and the Full Disk Access grant survive.
SIGN_ID="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/{print $2; exit}')"
if [ -n "${SIGN_ID:-}" ]; then
  echo "▸ Signing: $SIGN_ID"
  codesign --force --deep --sign "$SIGN_ID" --timestamp=none "$APP"
else
  echo "▸ NOTE: no Developer ID Application certificate found; leaving ad-hoc signature."
fi
codesign -dvv "$APP" 2>&1 | grep -i "authority=" | head -1 || true

echo "▸ Built: $APP"

if [[ "${1:-}" == "install" ]]; then
  DEST="/Applications"
  echo "▸ Installing to ${DEST} ..."
  pkill -f "MacFocus.app/Contents/MacOS/MacFocus" 2>/dev/null || true
  sleep 1
  rm -rf "$DEST/MacFocus.app"
  cp -R "$APP" "$DEST/MacFocus.app"

  echo "▸ Installed. Launch with: open $DEST/MacFocus.app"
  echo "  Then give it Full Disk Access (System Settings ▸ Privacy & Security)."
fi
