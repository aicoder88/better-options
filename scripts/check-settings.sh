#!/bin/sh
set -eu

# Checks that reading and writing the settings file leaves it byte for byte the
# same, so the file the 0.2 build left behind keeps working. Uses fixtures only.

. "$(dirname "$0")/check-common.sh"
build_check settings-check \
    "$ROOT_DIR/Sources/SettingsStore.swift" \
    "$ROOT_DIR/Sources/DeviceRegistry.swift" \
    "$ROOT_DIR/Sources/WheelCoalescer.swift" \
    "$ROOT_DIR/scripts/SettingsCheckSupport.swift"

if output=$("$CHECK_BINARY" --mismatch-probe 2>&1); then
    echo "The deliberate settings mismatch was missed." >&2
    exit 1
fi
case "$output" in
    *SYNTHETIC_PRIVACY_MARKER*) echo "The mismatch printed private data." >&2; exit 1 ;;
    *"FAIL synthetic mismatch: saving changed the file"*) ;;
    *) echo "The mismatch check did not reach the comparison." >&2; exit 1 ;;
esac
"$CHECK_BINARY"
