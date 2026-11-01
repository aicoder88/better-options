#!/bin/sh
set -eu

# Checks when Better Options decides Handy has frozen and needs restarting.

ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build/handy-freeze-check"

mkdir -p "$BUILD_DIR"
swiftc -O \
    -o "$BUILD_DIR/handy-freeze-check" \
    "$ROOT_DIR/Sources/HandyFreezeWatch.swift" \
    "$ROOT_DIR/scripts/handy-freeze-check/main.swift"

"$BUILD_DIR/handy-freeze-check"
