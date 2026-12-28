#!/usr/bin/env bash
# Builds build/Yardmaster.app (release) and signs it.
set -euo pipefail
cd "$(dirname "$0")/.."

# Xcode's toolchain: Command Line Tools ship without XCTest / Swift Testing.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

APP=Yardmaster
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
# Inside the dot-directory on purpose: Spotlight does not index it, so Launch Services never learns
# about this copy. A second registered copy with the same bundle id confuses default-browser resolution.
OUT=".build/$APP.app"

swift build -c release 2>&1 | grep -vE '^\[|^Compiling|^Emitting|^Linking' || true
test -x ".build/release/$APP"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp ".build/release/$APP" "$OUT/Contents/MacOS/$APP"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" Resources/Info.plist > "$OUT/Contents/Info.plist"
printf 'APPL????' > "$OUT/Contents/PkgInfo"
cp Resources/AppIcon.icns "$OUT/Contents/Resources/"   # regenerate with: swift scripts/make-icon.swift
install -m 755 Resources/yardmaster-helper.sh "$OUT/Contents/Resources/"   # App Store build: user copies it to Application Scripts

# A real identity keeps the app's identity stable across rebuilds, so macOS does not forget the
# default-browser choice. Developer ID first (what ships), then Apple Development, then ad-hoc.
identity() { security find-identity -v -p codesigning 2>/dev/null | awk -F'"' "/$1/ {print \$2; exit}"; }
IDENTITY="${YARDMASTER_SIGN_IDENTITY:-$(identity 'Developer ID Application.*DNLSQH52NW')}"
IDENTITY="${IDENTITY:-$(identity 'Developer ID Application')}"
IDENTITY="${IDENTITY:-$(identity 'Apple Development')}"
# YARDMASTER_SANDBOX=1 builds the App Store variant: App Sandbox on, Chrome reached through Launch Services.
SIGN_OPTS=()
if [ "${YARDMASTER_SANDBOX:-0}" = "1" ]; then SIGN_OPTS+=(--entitlements Resources/Sandbox.entitlements); fi
# Notarization requires the hardened runtime and a secure timestamp; the app needs no exceptions to it.
case "$IDENTITY" in "Developer ID"*) SIGN_OPTS+=(--options runtime --timestamp) ;; esac
codesign --force --sign "${IDENTITY:--}" ${SIGN_OPTS[@]+"${SIGN_OPTS[@]}"} "$OUT"

echo "built $OUT  v$VERSION ($BUILD_NUMBER)  signed: ${IDENTITY:-ad-hoc}  sandbox: ${YARDMASTER_SANDBOX:-0}"
