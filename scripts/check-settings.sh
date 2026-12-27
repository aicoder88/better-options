#!/bin/sh
set -eu

# Checks that reading and writing the settings file leaves it byte for byte the
# same, so the file the 0.2 build left behind keeps working. Uses fixtures only.

ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${BETTER_OPTIONS_CHECK_BUILD_DIR:-$ROOT_DIR/.build/settings-check}"

mkdir -p "$BUILD_DIR"
swiftc -O \
    -o "$BUILD_DIR/settings-check" \
    "$ROOT_DIR/Sources/SettingsStore.swift" \
    "$ROOT_DIR/Sources/DeviceRegistry.swift" \
    "$ROOT_DIR/Sources/WheelCoalescer.swift" \
    "$ROOT_DIR/scripts/settings-check/main.swift"

if output=$("$BUILD_DIR/settings-check" --mismatch-probe 2>&1); then
    echo "The deliberate settings mismatch was missed." >&2
    exit 1
fi
case "$output" in
    *SYNTHETIC_PRIVACY_MARKER*) echo "The mismatch printed private data." >&2; exit 1 ;;
    *"FAIL synthetic mismatch: saving changed the file"*) ;;
    *) echo "The mismatch check did not reach the comparison." >&2; exit 1 ;;
esac
"$BUILD_DIR/settings-check"
