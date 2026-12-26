#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -Osize -whole-module-optimization -o .build/mx-check \
    Sources/DeviceRegistry.swift Sources/MXHardware.swift Sources/SettingsStore.swift \
    Sources/HIDDeviceMonitor.swift Sources/SideButtonPairing.swift Sources/EventTapController.swift \
    Sources/WheelCoalescer.swift scripts/mx-check/main.swift
.build/mx-check
swiftc -O Sources/WheelCoalescer.swift scripts/wheel-check/main.swift -o .build/wheel-check-test
.build/wheel-check-test
