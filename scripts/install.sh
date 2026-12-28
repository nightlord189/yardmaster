#!/usr/bin/env bash
# Builds, installs into ~/Applications, registers with Launch Services and starts the agent.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=Yardmaster
DEST="${YARDMASTER_INSTALL_DIR:-$HOME/Applications}"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

scripts/build.sh

mkdir -p "$DEST"
pkill -x "$APP" 2>/dev/null || true
# Older builds landed in build/, which Spotlight registers with Launch Services; make sure it is gone.
if [ -d "build/$APP.app" ]; then "$LSREGISTER" -u "build/$APP.app" || true; rm -rf "build/$APP.app"; fi
rm -rf "$DEST/$APP.app"
cp -R ".build/$APP.app" "$DEST/"
"$LSREGISTER" -f "$DEST/$APP.app"
open -g -a "$DEST/$APP.app" --args --agent

echo "installed $DEST/$APP.app, agent started"
echo "make it the default browser (macOS will ask you to confirm):"
echo "  \"$DEST/$APP.app/Contents/MacOS/$APP\" --set-default"
