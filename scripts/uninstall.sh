#!/usr/bin/env bash
# Hands the default-browser role back to Chrome, stops the agent and removes the app.
# Config and log are kept; pass --purge to delete them too.
set -euo pipefail

APP=Yardmaster
DEST="${YARDMASTER_INSTALL_DIR:-$HOME/Applications}"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

if [ -x "$DEST/$APP.app/Contents/MacOS/$APP" ]; then
    "$DEST/$APP.app/Contents/MacOS/$APP" --restore-default || true
fi
pkill -x "$APP" 2>/dev/null || true
if [ -d "$DEST/$APP.app" ]; then
    "$LSREGISTER" -u "$DEST/$APP.app" || true
    rm -rf "$DEST/$APP.app"
fi
if [ "${1:-}" = "--purge" ]; then
    rm -rf "$HOME/Library/Application Support/$APP" "$HOME/Library/Logs/$APP"
    defaults delete com.aburavov.yardmaster 2>/dev/null || true
fi
echo "removed $DEST/$APP.app"
