# Verify Better Options menu and hold paths

Remove redundant callbacks and forwarding methods. Keep all permission checks, retry attempts and recording controls. Run the steps in order because both use the same coordinator and simulated callbacks.

1. DONE Keep explicit menu refreshes after starting the event tap and rely on the store callback after reset (B21, B23). [astra/high]
   -> verify: Compare launch, manual requests, polling, missing permission, failed installation, retries and resets in isolated Swift. Check that rollback precedes the failure notification and that the store change callback precedes the binding callback. Keep the device monitor callback.
   Evidence: On 29 December 2026 the baseline recorded 470 menu refreshes in 128 launch cases, 25 in 32 manual requests, 73 in 16 polling cases and eight in four resets. A separate timer case covered a released coordinator.
   Passed: The revised excerpts produced 256 refreshes at launch, 16 for manual requests, 64 for polling and four for resets. Comparing all recorded events found only the expected refresh reductions. Retry, prompt and polling decisions matched. The failed reset restored the old bindings before reporting failure, then notified change before bindings.
   Writes: Sources/AppCoordinator.swift
   Writes: Sources/EventTapController.swift
   Creates: docs/plans/verify-better-options-menu-and-hold-paths.md
   Writes: docs/plans/verify-better-options-menu-and-hold-paths.md

2. DONE Call the hold start directly and resolve the keyboard binding in the consuming callback (B18, B29). [astra/high]
   -> verify: Compare hold ownership, wrong releases, inactive or restarting dictation, failed starts, toggles, keyboard fallback, profile overrides, usage and unsupported bindings. Check all callers and type check all 21 app sources. Confirm that deliberately wrong alternatives fail.
   Evidence: The original Swift excerpts passed 256 hold cases, two toggle cases, 800 keyboard cases and one keyboard callback after coordinator release. Only one caller used the recording dispatcher and it always requested a start.
   Writes: Sources/AppCoordinator.swift
   Passed: The isolated probe compiled Swift excerpts with in-memory replacements for operating system calls, storage, timers and UI. The keyboard and recording traces matched before and after the edit. The combined 1,240 cases detected 16 deliberate changes through assertions or trace differences. These included missing retries, incorrect keyboard lookup, ownership errors and missing rollback.
   Passed: Scanning 21 app sources found no remaining callers of the removed helpers. Swift type checking passed before and after with two existing deprecation warnings. No app or live device ran. The Swift package build remains unverified under the existing sandbox limits.
   Revision: cb6f25793165e6bd3beb32a60c96f0e3eaad59e0 plus F0003, F0007, F0010 and F0020. SHA-256 over sorted file IDs, tabs, SHA-256 values and newlines was 02c8a33d68b0cd7eb2d8cee1ea577b83b3f152e33f18221ecf6f7a21fa063f7f.
   Writes: Sources/HandyIntegration.swift
   Writes: Sources/SystemActionSender.swift
   Writes: docs/plans/verify-better-options-menu-and-hold-paths.md

## Traps

- Keep the second launch attempt. A failed installation or changed permission can make it necessary.
- Keep the separate release and toggle paths. Store ownership only when a hold actually starts.
- Run only isolated Swift with fake settings, taps, processes, timers and UI. Never run the app or use real settings, permissions, hardware, keys, events or signals.

/tier /Volumes/970/dev/better-options/docs/plans/verify-better-options-menu-and-hold-paths.md
