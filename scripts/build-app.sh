#!/usr/bin/env bash
# Builds build/ControlPlus.app with only the Command Line Tools (no Xcode required).
#   scripts/build-app.sh                 # ad-hoc signed
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh   # signed + hardened runtime
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG" --arch arm64
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)"

APP="build/ControlPlus.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ControlPlus" "$APP/Contents/MacOS/ControlPlus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
if [[ "$CONFIG" == "release" ]]; then strip -x "$APP/Contents/MacOS/ControlPlus"; fi

IDENTITY="${SIGN_IDENTITY:--}"
SIGN_ARGS=(--force --sign "$IDENTITY" --entitlements Resources/ControlPlus.entitlements)
if [[ "$IDENTITY" != "-" ]]; then SIGN_ARGS+=(--options runtime --timestamp); fi
codesign "${SIGN_ARGS[@]}" "$APP"

echo "Built $APP"
