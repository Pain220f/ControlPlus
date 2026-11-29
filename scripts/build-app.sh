#!/usr/bin/env bash
# Builds build/ControlPlus.app with only the Command Line Tools (no Xcode required).
#   scripts/build-app.sh                 # ad-hoc signed
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh   # Developer ID signed
# Both are signed with the Hardened Runtime.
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
# Hardened Runtime is always on (ad-hoc included): it blocks DYLD_INSERT_LIBRARIES and other
# code injection that would otherwise inherit the app's Audio Recording / Accessibility grants.
SIGN_ARGS=(--force --sign "$IDENTITY" --options runtime --entitlements Resources/ControlPlus.entitlements)
if [[ "$IDENTITY" != "-" ]]; then SIGN_ARGS+=(--timestamp); fi
codesign "${SIGN_ARGS[@]}" "$APP"

echo "Built $APP"
