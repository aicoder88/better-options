# Verify Better Options volume changes

Apply the same step to each channel and prevent an extra volume change after a partial write. Each channel stops at its own limit, so clipping can change the difference between levels. Keep the existing master control and volume preview. All four steps share the volume sender and run in order.

1. DONE Exercise the real volume decision with fake audio and keys, then fix partial writes and independent channel levels (B9). [astra/high]
   -> verify: Reproduce the original balance and fallback errors before the fix. Check signed steps, master priority, read failures, both partial-write orders, mute behavior, limits, repeated changes and failed readback. A fake output must implement every device and key operation.
   Evidence: With fake audio on 29 December 2026 the original sender set both 0.25 and 0.75 to 0.3125. Failure on either side sent a second adjustment. Master output and total failure were the neighboring controls.
   Passed: The isolated optimized Swift test preserved independent levels, master priority, signed fallback counts, clamping and mute behavior. It checked read failures, both partial-write orders, a changed default device, failed readback and 2,000 alternating adjustments. The unchanged test logic caught nine deliberately wrong implementations in memory.
   Evidence: Run swiftc -O Sources/MediaKeySender.swift scripts/device-control-check/main.swift -o "$SCR/audio" in the isolated compiler environment. Run only the resulting fake-output test. Both runs passed before and after the caller cleanup.
   Writes: Sources/MediaKeySender.swift
   Creates: scripts/device-control-check/main.swift
   Writes: scripts/device-control-check/main.swift
   Creates: docs/plans/verify-better-options-device-controls.md
   Writes: docs/plans/verify-better-options-device-controls.md

2. DONE Replace three single-use volume wrappers with their existing calls (B19). [astra/high]
   -> verify: Compare all callers, preserve the signed step and preview default, run the synthetic volume checks again and type check the app sources without launching them.
   Writes: Sources/MediaKeySender.swift
   Passed: An isolated caller probe verified the original and revised signed steps, returned values, pass-through and preview fallback with fake operations. The 21 Swift inputs passed isolated type checking with only the existing deprecation warnings on lines 217 and 218 of HardwareSettings.swift. Real audio and device behavior were outside the check.
   Revision: a585b7836fa2a729615a89b2b8def3788b01cf5f plus F0003, F0015, F0020 and N0004. SHA-256 over sorted file IDs, tabs, SHA-256 values and newlines was ed55739a08bc5dc1a16c3954cf5ce739bbff1838b11ae4831d51fd85963b8b01.
   Writes: Sources/SystemActionSender.swift
   Writes: Sources/AppCoordinator.swift
   Writes: docs/plans/verify-better-options-device-controls.md

3. DONE Use the loudest channel for the display after a complete write and stop fallback if the output changes (B9, BETTER-NEW-6, BETTER-NEW-7). [astra/high]
   -> verify: Check both channel orders, independent clipping, readable preview levels, partial readback and stable signed fallback counts. Simulate replacement and disappearance before and during a batch. Run the optimized fake test and isolated type check.
   Evidence: With levels 0.25 and 0.75, four steps down used to show zero and leave mute on in one channel order. A changed output also received two simulated keys after both writes failed.
   Passed: Both orders now show 0.5 in the display and preview and request one mute clear. The changed output received no simulated key. The optimized test covered 100 pairs of failed batches and 2,000 alternating adjustments. An isolated Swift grid also passed 2,312 complete writes, 4,624 partial writes and 16 output changes. All 21 app sources passed type checking with the same two deprecation warnings.
   Evidence: The sender checks the default before each fallback key. A change between that check and delivery remains possible because the operating system routes the key. These tests used only fake outputs.
   Revision: The same four code IDs as step 2 now have aggregate SHA-256 d1d1e8d17ed5a6597f0ba006d0c5884b1d6aa344978214bcfee87d14bce89b93.
   Writes: Sources/MediaKeySender.swift
   Writes: scripts/device-control-check/main.swift
   Writes: docs/plans/verify-better-options-device-controls.md

4. DONE Report a stereo level only when both channels can be read (BETTER-NEW-8, BETTER-NEW-9). [astra/high]
   -> verify: Check both partial-write orders against the actual levels of both channels. Check unavailable readings after a partial write, in the preview and after fallback. Preserve master, mono, signed steps, the preview placeholder and the device change guard. Repeat the optimized fake checks and isolated type check.
   Evidence: With levels 0.25 and 0.75, refusing the louder channel after four steps down left 0 and 0.75 but displayed zero in both orders. The earlier grid checked only the channel that changed. Comparing the display with both final levels found 2,176 errors in 4,624 partial writes. The earlier code reported a level despite a missing reading in all 4,624 preview and fallback cases.
   Passed: On 29 December 2026 the same fake outputs showed 0.75 in both orders. The corrected grid passed 2,312 complete changes and 4,624 cases each for partial writes, missing preview readings and missing fallback readings. A separate fake removed known channels after writes in 36 cases. The sender reported no level if any reading failed. Partial writes sent no keys and left mute alone.
   Passed: The optimized test from step 1 and the 21-source type check passed with the same two warnings. The preview still uses 0.5 when the level is unknown. All device operations were simulated.
   Revision: The same four code IDs as step 2 now have aggregate SHA-256 f653b7c37bdc7b7d87dc7dc9e9a62376fa42da5ae3c69a033bff47b2dbe42099.
   Writes: Sources/MediaKeySender.swift
   Writes: scripts/device-control-check/main.swift
   Writes: docs/plans/verify-better-options-device-controls.md

## Traps

- No real audio, key events, hardware, settings, app, window or installer may run.
- A failed display read after one successful write must never send a fallback key.
- Keep the selected device throughout a write. Read each level before starting writes.

/tier /Volumes/970/dev/better-options/docs/plans/verify-better-options-device-controls.md
