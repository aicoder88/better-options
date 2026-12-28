#!/bin/sh
set -eu

# Checks when Better Options decides Handy has frozen and needs restarting.

. "$(dirname "$0")/check-common.sh"
build_check handy-freeze-check \
    "$ROOT_DIR/Sources/HandyFreezeWatch.swift"

"$CHECK_BINARY"
