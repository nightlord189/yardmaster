#!/usr/bin/env bash
# Direct distribution: Developer ID build → notarized, stapled build/Yardmaster-<version>.dmg.
#
# One-time setup (asks for an app-specific password from account.apple.com and keeps it in Keychain):
#   xcrun notarytool store-credentials tgc-notary --apple-id <apple id> --team-id <team id>
#
# YARDMASTER_SKIP_NOTARIZE=1 skips the two Apple round trips, for checking the image locally.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=Yardmaster
VERSION="$(tr -d '[:space:]' < VERSION)"
PROFILE="${YARDMASTER_NOTARY_PROFILE:-tgc-notary}"
TEAM="${YARDMASTER_TEAM_ID:-DNLSQH52NW}"
IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' -v team="($TEAM)" '/Developer ID Application/ && index($2, team) {print $2; exit}')"
[ -n "$IDENTITY" ] || { echo "no Developer ID Application certificate for team $TEAM in Keychain" >&2; exit 1; }
NOTARIZE=1
[ "${YARDMASTER_SKIP_NOTARIZE:-0}" = "1" ] && NOTARIZE=0

notarize() {  # <file to upload>
    xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait
}

YARDMASTER_SIGN_IDENTITY="$IDENTITY" scripts/build.sh
BUNDLE=".build/$APP.app"
codesign --verify --deep --strict "$BUNDLE"

mkdir -p build
# The app is notarized and stapled on its own first, so it also passes Gatekeeper offline once it is
# dragged out of the image; the image gets its own ticket after that.
if [ "$NOTARIZE" = 1 ]; then
    ZIP="build/$APP-$VERSION.zip"
    ditto -c -k --keepParent "$BUNDLE" "$ZIP"
    notarize "$ZIP"   # the zip is only the upload container; the ticket is stapled to the .app itself
    xcrun stapler staple "$BUNDLE"
    rm -f "$ZIP"
fi

STAGE=build/dmg
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$BUNDLE" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="build/$APP-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "$APP" -srcfolder "$STAGE" -ov -format UDZO -quiet "$DMG"
rm -rf "$STAGE"
codesign --sign "$IDENTITY" --timestamp "$DMG"

if [ "$NOTARIZE" = 1 ]; then
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
    spctl --assess --type execute --verbose=2 "$BUNDLE"
fi
echo "built $DMG  ($(du -h "$DMG" | cut -f1))  notarized: $NOTARIZE"
