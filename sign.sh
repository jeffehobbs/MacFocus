#!/bin/bash
# sign_app <app> <identity> [codesign args…]
#
# Signs MacFocus.app and the Sparkle.framework inside it, innermost first.
# codesign seals each bundle's contents into its signature, so signing the app
# before a nested helper invalidates the app's seal, and notarization rejects
# it. `--deep` papers over this and Apple discourages it; this is the explicit
# version. An ad-hoc app can't load the Developer ID-signed framework (dyld
# rejects "different Team IDs"), so local builds need this too.
#
# Sparkle's XPC services are only used by sandboxed apps; they're kept and
# signed anyway — a mistake here breaks updates for every copy in the field.
sign_app() {
  local app="$1" identity="$2"; shift 2
  local sparkle="$app/Contents/Frameworks/Sparkle.framework"
  local target
  for target in \
    "$sparkle/Versions/B/XPCServices/Downloader.xpc" \
    "$sparkle/Versions/B/XPCServices/Installer.xpc" \
    "$sparkle/Versions/B/Updater.app" \
    "$sparkle/Versions/B/Autoupdate" \
    "$sparkle" \
    "$app"
  do
    [ -e "$target" ] || continue
    codesign --force --sign "$identity" "$@" "$target"
  done
}
