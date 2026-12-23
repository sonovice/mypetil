#!/usr/bin/env bash
# Builds the disk image to hand out: build/mypetil-<version>.dmg, for all Macs, signed with the
# Developer ID and notarized by Apple.
#
# Notarization needs the credentials of the Apple developer account in the keychain, once:
#   xcrun notarytool store-credentials mypetil --apple-id <e-mail> --team-id <team>
#   MYPETIL_NOTARY_PROFILE=mypetil scripts/release.sh
# Without the profile the image is built but macOS refuses to open the app on other Macs.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(cat VERSION)"
DMG="build/mypetil-$VERSION.dmg"
VOLUME="mypetil $VERSION"

scripts/bundle.sh --release
APP=build/release/mypetil.app
codesign --verify --deep --strict "$APP"

STAGE="$(mktemp -d)"
DRAFT="$STAGE/draft.dmg"
trap 'hdiutil detach "/Volumes/$VOLUME" -quiet 2>/dev/null || true; rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/image/.background"
cp -R "$APP" "$STAGE/image/"
cp Resources/dmg/background.tiff "$STAGE/image/.background/"
ln -s /Applications "$STAGE/image/Applications"
hdiutil create -quiet -srcfolder "$STAGE/image" -volname "$VOLUME" -fs HFS+ -format UDRW "$DRAFT"
hdiutil attach -quiet -noautoopen "$DRAFT"

# The window's look is stored in the image by the Finder.
osascript <<SCRIPT
tell application "Finder"
    tell disk "$VOLUME"
        open
        set theWindow to container window
        set current view of theWindow to icon view
        set toolbar visible of theWindow to false
        set statusbar visible of theWindow to false
        set bounds of theWindow to {200, 200, 800, 608}
        set theOptions to icon view options of theWindow
        set arrangement of theOptions to not arranged
        set icon size of theOptions to 128
        set text size of theOptions to 13
        set background picture of theOptions to file ".background:background.tiff"
        set position of item "mypetil.app" to {150, 180}
        set position of item "Applications" to {450, 180}
        update without registering applications
        delay 1
        close
    end tell
end tell
SCRIPT
sync
hdiutil detach "/Volumes/$VOLUME" -quiet
rm -f "$DMG"
hdiutil convert -quiet "$DRAFT" -format ULFO -o "$DMG"

IDENTITY="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application.*\)/\1/p')"
codesign --force --timestamp --identifier com.sonovice.mypetil.dmg --sign "${MYPETIL_SIGN_IDENTITY:-$IDENTITY}" "$DMG"

if [[ -n "${MYPETIL_NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$MYPETIL_NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG"
else
    echo "warning: not notarized (MYPETIL_NOTARY_PROFILE is not set)." >&2
fi
echo "Built $DMG"
