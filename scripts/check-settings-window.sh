#!/bin/sh
set -eu

# Checks the settings window: that it builds and lays out, that picking a
# different action writes the settings file right away, and that the change is
# still there next time. Reads nothing from and writes nothing to the real
# settings file — every write goes to a throwaway copy.

. "$(dirname "$0")/check-common.sh"
build_check settings-window-check \
    "$ROOT_DIR/Sources/SettingsStore.swift" \
    "$ROOT_DIR/Sources/DeviceRegistry.swift" \
    "$ROOT_DIR/Sources/MXHardware.swift" \
    "$ROOT_DIR/Sources/HardwareSettings.swift" \
    "$ROOT_DIR/Sources/SettingsView.swift" \
    "$ROOT_DIR/Sources/SettingsWindowController.swift" \
    "$ROOT_DIR/scripts/SettingsCheckSupport.swift"

"$CHECK_BINARY"
