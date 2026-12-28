#!/bin/sh
set -eu

# Checks that a side button's press and release always reach the apps together,
# so the Mac can never be left thinking the button is still held.

. "$(dirname "$0")/check-common.sh"
build_check side-button-check \
    "$ROOT_DIR/Sources/SideButtonPairing.swift"

"$CHECK_BINARY"
