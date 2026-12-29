# Verify Better Options device state

Keep model matching, connection order and button releases unchanged while removing unused code. Run both steps in order because the same simulated devices check both changes.

1. DONE Remove unused device properties and check connected names directly (B16, B17). [astra/high]
   -> verify: Check callers and the menu. Compare fake registration, duplicate interfaces, unknown products, reconnects and owner identity. Exercise the registry checks with no devices, one device and two in order. Preserve the vendor filter, known model ID and mouse and keyboard selection.
   Evidence: On 29 December 2026 the menu used connected devices and battery data directly. Only three registry assertions used the joined name. The original 19 registry assertions and the synthetic registration checks passed.
   Passed: The same 19 assertions passed after the edit, including direct checks of connected names. The isolated Swift probe used the registry, the mouse and keyboard assertions and the monitor registration logic with fake properties and device handles. Duplicate interfaces shared the model ID, distinct owners stayed separate, and reconnecting assigned a new owner. Reversing the list or replacing the model ID with the product name failed the probe.
   Writes: Sources/HIDDeviceMonitor.swift
   Writes: Sources/DeviceRegistry.swift
   Writes: scripts/settings-check/main.swift
   Creates: docs/plans/verify-better-options-device-state.md
   Writes: docs/plans/verify-better-options-device-state.md

2. DONE Share the guarded thumb-button release while preserving removal order (B24). [astra/high]
   -> verify: Compare release traces before and after the edit. Include idle and pressed states, recovery, disable, a dropped hold, removal, repeated reports, same-model owners and callbacks that reenter the handler. Type check the 21 app sources and five settings-check inputs.
   Evidence: Before editing, 28 simulated sequences passed. Recovery released before resending. Disable sent the command before release. A dropped hold released before reactivation. Removal detached the session, stopped reports, unscheduled and closed before release. The other three paths cleared the pressed flag before calling back.
   Passed: An isolated Swift probe used the release, reporting, recovery, removal and report-handling logic with in-memory replacements for I/O and logging. All 28 sequences matched, including repeated calls, callbacks that reentered recovery or removal, and two owners of the same model. The probe detected eight deliberate changes to release guards, owner, flag updates and order.
   Passed: Before and after the edit the app sources and settings-check inputs passed type checking. Only the two existing warnings on lines 217 and 218 of HardwareSettings.swift appeared. Only simulated operations ran. The Swift package build remains unverified under the existing sandbox limits.
   Revision: e92931d6a2e5d4edc78457fe48828ac286973767 plus F0006, F0008, F0021 and F0039. The SHA-256 over sorted file IDs, tabs, SHA-256 values and newlines was cef5bbd555e9650dcb8a3a743001e3d46aec533aa3de5ee3e8c1c71d0584bb33.
   Writes: Sources/ThumbButtonDiverter.swift
   Writes: docs/plans/verify-better-options-device-state.md

## Traps

- Run only isolated Swift simulations with in-memory replacements for device I/O. Never run the app, GUI, real settings, keys or hardware.
- Keep the existing connection identity policy and wheel behavior. Leave B6 separate.
- A removed state is already outside the device table. Keep its pressed flag unchanged and send its actual owner to the callback.

/tier /Volumes/970/dev/better-options/docs/plans/verify-better-options-device-state.md
