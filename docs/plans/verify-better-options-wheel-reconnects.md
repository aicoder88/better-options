# Verify Better Options wheel reconnects

Keep complete wheel steps on their existing schedule. Discard only the unfinished part after the last interface for a mouse model disappears. Both steps use the same wheel check.

1. DONE Reproduce the partial step crossing a reconnect and add a focused regression (B6). [astra/high]
   -> verify: In isolated Swift, show that two old ticks and one new tick can form a step at sensitivity three. Also cover complete pending steps, old carried ticks plus queued ticks, direction changes and unrelated models.
   Evidence: On 29 December 2026 the original wheel check passed. The added Swift regression recorded three incorrect first-tick totals using the original code and a no-op removal callback. With two carried ticks and zero, three or six pending ticks at sensitivity three, the first tick after reconnect produced one extra step.
   Passed: The final regression also checks the second new tick. The baseline replay failed eight assertions across five queue lengths. The revised code passed every assertion. Compile Sources/WheelCoalescer.swift and scripts/wheel-check/main.swift together with swiftc -O in isolated scratch and run only that check.
   Writes: scripts/wheel-check/main.swift
   Creates: docs/plans/verify-better-options-wheel-reconnects.md
   Writes: docs/plans/verify-better-options-wheel-reconnects.md

2. DONE Deliver a last-interface notification in wheel order and discard only the old remainder (B6). [astra/high]
   -> verify: Compare fake removal, replacement, sibling interfaces and reentrant callbacks. Check the original deadline, complete steps, immediate feedback and weak callback lifetime. Build the 21 approved Swift inputs without running the app.
   Passed: The isolated Swift arithmetic check covered 10,890 combinations of sensitivity, carry, queued ticks, older deferred input and new ticks. Whole old steps stayed pending. Only the new ticks contributed to the next remainder.
   Passed: A Swift probe used the removal and scheduling logic with a fake queue and device handles. All 112 cases passed, including replacement during a disconnect callback, immediate and delayed input, a surviving interface, unrelated devices and direction changes. Separate checks confirmed the pending deadline and weak callback lifetime. The probe detected 11 deliberately incorrect implementations.
   Evidence: The 21 Swift inputs linked before and after the edit with two existing deprecation warnings. Neither app executable ran. The Swift package build remains unverified under the existing sandbox limits.
   Revision: dc50ddcddeb83659c92ca2ab83fbbc0a85b1d3aa plus F0003, F0008, F0023 and F0043. SHA-256 over sorted file IDs, tabs, SHA-256 values and newlines was 2a31c8d69fd416a9b500b5a18b4c17962beab5ebe2158415bf62092ec9e81ed9.
   Writes: Sources/HIDDeviceMonitor.swift
   Writes: Sources/AppCoordinator.swift
   Writes: Sources/WheelCoalescer.swift
   Writes: docs/plans/verify-better-options-wheel-reconnects.md

## Traps

- Run only isolated Swift checks with synthetic input. Never run the app, UI, installer, hardware, keys, real settings or system actions.
- A model can have several interfaces. Do not treat each interface as a physical mouse or change saved identifiers.
- Leave simultaneous same-model devices, dictation ownership and native input pairing open. Keep focus and settings resets unchanged.

/tier /Volumes/970/dev/better-options/docs/plans/verify-better-options-wheel-reconnects.md
