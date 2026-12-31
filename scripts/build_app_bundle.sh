#!/bin/sh
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
case "${1:-}" in
    "") APP_DIR="$ROOT_DIR/dist/BetterOptions.app" ;;
    --apple-development)
        : "${BETTER_OPTIONS_SIGNING_IDENTITY:?Choose the approved Apple Development certificate fingerprint}"
        APP_DIR="$ROOT_DIR/dist/AppleDevelopment/BetterOptions.app"
        ;;
    *) echo "Usage: $0 [--apple-development]" >&2; exit 2 ;;
esac
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"

cd "$ROOT_DIR"
# A build that would leave a mouse button stuck down never gets made.
"$ROOT_DIR/scripts/check-side-button.sh"
"$ROOT_DIR/scripts/check-mx.sh"
sh "$ROOT_DIR/scripts/check-toggle-reconnect.sh"
# Keep the symbols outside the distributed executable. Only sign after stripping.
mkdir -p "$ROOT_DIR/.build/release"
swiftc -module-name BetterOptions -target "$(uname -m)-apple-macosx13.0" \
    -whole-module-optimization -Osize Sources/*.swift -o "$ROOT_DIR/.build/release/BetterOptions"
strip -S -x "$ROOT_DIR/.build/release/BetterOptions"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp -X "$ROOT_DIR/AppBundle/Info.plist" "$APP_DIR/Contents/Info.plist"
if [ "${1:-}" = --apple-development ]; then
    info="$APP_DIR/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string com.dgcode88.betteroptions.apple "$info"
    plutil -replace CFBundleName -string "Better Options Apple" "$info"
    plutil -replace CFBundleDisplayName -string "Better Options Apple" "$info"
fi
cp -X "$ROOT_DIR/.build/release/BetterOptions" "$MACOS_DIR/BetterOptions"
chmod +x "$MACOS_DIR/BetterOptions"

# On external drives macOS stores attributes next to a file in AppleDouble
# files. The signer otherwise tries to sign ._BetterOptions as another binary.
archive_metadata() {
    for entry in "$APP_DIR"/._* "$APP_DIR"/Contents/._* "$MACOS_DIR"/._* "$APP_DIR"/Contents/_CodeSignature/._*; do
        [ -f "$entry" ] || continue
        [ "$(od -An -tx1 -N4 "$entry" | tr -d ' ')" = 00051607 ] || continue
        saved="$(mktemp "$ROOT_DIR/.build/$(basename "$entry").XXXXXX")"
        mv -f "$entry" "$saved"
    done
}
archive_metadata
# Sign with the machine's own long-lived signing identity, not ad-hoc.
#
# An ad-hoc signature changes every single build, and macOS ties Accessibility
# and Input Monitoring to the exact signature it approved. A new build was
# therefore a stranger, and the mouse went dead until both switches were
# granted again. This happened on 2026-09-10 and cost the volume wheel two days.
# A fixed identity keeps the same signature across builds, so the grants stick.
SIGNING_IDENTITY="${BETTER_OPTIONS_SIGNING_IDENTITY:-91CEC2476265A71B2046EE5A18CDAE87528AE625}"

if [ "${1:-}" = --apple-development ]; then
    security find-identity -v -p codesigning | awk -v id="$SIGNING_IDENTITY" '
        $2 == id && /"Apple Development:/ { found = 1 }
        END { exit !found }
    ' || { echo "Approved Apple Development identity unavailable." >&2; exit 1; }
    codesign --force --sign "$SIGNING_IDENTITY" --identifier com.dgcode88.betteroptions.apple "$APP_DIR"
elif security find-identity -v -p codesigning | grep -q "$SIGNING_IDENTITY"; then
    codesign --force --sign "$SIGNING_IDENTITY" --identifier com.dgcode88.betteroptions "$APP_DIR"
else
    echo "WARNING: signing identity $SIGNING_IDENTITY not found; falling back to ad-hoc." >&2
    echo "         macOS will drop Accessibility and Input Monitoring for this build." >&2
    codesign --force --sign - --identifier com.dgcode88.betteroptions "$APP_DIR"
fi

archive_metadata
codesign --verify --strict "$APP_DIR"
echo "$APP_DIR"
