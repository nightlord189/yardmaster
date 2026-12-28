#!/usr/bin/env bash
# Builds the App Store variant and wraps it into a .pkg for App Store Connect.
# Needs a paid Apple Developer Program membership: the certificates and the provisioning profile below
# only exist for enrolled accounts. Until then this script is untested.
#
#   APPLE_TEAM_ID=XXXXXXXXXX scripts/package-appstore.sh
#
# Then upload build/Yardmaster.pkg with Transporter, or:
#   xcrun altool --upload-app -f build/Yardmaster.pkg -t macos --apiKey … --apiIssuer …
set -euo pipefail
cd "$(dirname "$0")/.."

APP=Yardmaster
: "${APPLE_TEAM_ID:?set APPLE_TEAM_ID to your 10-character team id}"
APP_CERT="${YARDMASTER_APPSTORE_APP_CERT:-Apple Distribution}"
PKG_CERT="${YARDMASTER_APPSTORE_PKG_CERT:-3rd Party Mac Developer Installer}"
PROFILE="${YARDMASTER_PROVISIONING_PROFILE:-Resources/Yardmaster_AppStore.provisionprofile}"

# The App Store build must be sandboxed; the helper script inside the bundle is what makes profiles work there.
YARDMASTER_SANDBOX=1 scripts/build.sh
OUT=".build/$APP.app"

# The provisioning profile ties the bundle id and team to the app; App Store Connect rejects builds without it.
if [ -f "$PROFILE" ]; then
    cp "$PROFILE" "$OUT/Contents/embedded.provisionprofile"
else
    echo "warning: no provisioning profile at $PROFILE — download it from developer.apple.com first" >&2
fi

# Re-sign with the distribution identity, keeping the sandbox entitlements plus the team identifier.
ENTITLEMENTS=build/appstore.entitlements
mkdir -p build
/usr/libexec/PlistBuddy -c "Print" Resources/Sandbox.entitlements > /dev/null
cp Resources/Sandbox.entitlements "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $APPLE_TEAM_ID.com.aburavov.yardmaster" "$ENTITLEMENTS" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $APPLE_TEAM_ID" "$ENTITLEMENTS" 2>/dev/null || true
codesign --force --options runtime --timestamp --sign "$APP_CERT" --entitlements "$ENTITLEMENTS" "$OUT"

productbuild --component "$OUT" /Applications --sign "$PKG_CERT" "build/$APP.pkg"
echo "built build/$APP.pkg — upload it to App Store Connect"
