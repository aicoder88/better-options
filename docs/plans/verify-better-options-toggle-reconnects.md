# Verify Better Options toggle reconnects

Stop dictation started by a wheel tick or keyboard tap when the last interface for its model disappears, even if a replacement connects before the app checks again. Step 2 depends on step 1. Both update this worksheet.

Job claim by lead_better_options for B6 only, with four working files. The coordinator records the measured checks separately.

| Part | Result |
| --- | --- |
| Simulated input | A regression for both models |
| Removal and recording | One stop before the replacement's first tap |

1. DONE Capture the failed mouse and keyboard sequences in a focused Swift check. [astra/high]
   -> verify: Extract the actual removal, queue, toggle and recording handlers. Run them with fake handles, a controlled queue, synthetic bindings and a recording spy. Confirm failures before editing either source.
   Evidence: On 29 December 2026 direct isolated swiftc -O checks on 066a7fbe1feebfd1b0d745f9bda23fe98efcbee5 failed 80 of 260 sequences. Forty left recording on and 40 lost the next start. All 180 controls and 40 separate wheel deadline checks passed. The first fixture omitted a sibling tap. This count includes the corrected tap.
   Passed: The saved script reproduced all 80 failures on the unchanged sources. The first carry check bypassed the wheel sensitivity setting. Sending the follow-up tick through the input handler fixed that fixture. The shell uses printf so it needs no temporary input outside the sandbox.
   Creates: scripts/check-toggle-reconnect.sh
   Writes: scripts/check-toggle-reconnect.sh
   Creates: docs/plans/verify-better-options-toggle-reconnects.md
   Writes: docs/plans/verify-better-options-toggle-reconnects.md

2. DONE Record the last interface removal in input order for both models and end only the matching active toggle. [astra/high]
   -> verify: Replay the failed sequences and controls. Cover input waiting before removal, replacement inside the disconnect callback, replacement before the queued check, a later reconnect, no replacement, surviving interfaces, unrelated devices and button holds. The replacement's first tap starts a new recording.
   -> verify: Repeat the wheel check in docs/plans/verify-better-options-wheel-reconnects.md with synthetic input. Keep complete pending steps and their deadline across fast replacement. Discard only the old mouse remainder. Keep unrelated wheel input and existing focus and settings resets intact.
   Passed: In an isolated shell with a disposable Swift cache, sh scripts/check-toggle-reconnect.sh passed all 260 sequences and 40 wheel deadline and carry checks. The original wheel test passed. Ten more checks covered repeated replacement, complete removal, matching button owner, normal reset and weak callback lifetime.
   Passed: Seven incorrect variants failed. They removed the sibling, owner or model guard, skipped keyboards, cancelled scheduled steps, stopped before queued input or queued the stop after disconnect.
   Revision: The full-index binary diff of the two sources against 066a7fbe1feebfd1b0d745f9bda23fe98efcbee5 has SHA-256 57d720d86f613fe7a0467902a24a92d5e3d56146883f9a4342427851414fa23b. The test has SHA-256 494ba28531737dc41456ecd16750fde8c207b5abb6c8a022ed2492dc886d9380.
   Evidence: Review of the first revision exposed two timing gaps. Four new Swift cases failed six assertions. A replacement keyboard between two callbacks lost the scheduled mouse step from five ticks at sensitivity three. A later unplug ended a recording before the queued stop in both orders of mouse and keyboard.
   Passed: The revised handlers queue removal and refresh together before a replacement can send input. Only button holds use the live list as a release fallback. All 260 sequences, four new timing cases, 40 wheel checks and the separate wheel regression passed.
   Passed: A separate Swift replay passed 1,296 combinations of nine sensitivities, zero through 15 ticks and nine timings. Four owner and reset controls also passed. Keep the full reset if the model remains absent.
   Revision: The second full-index binary source diff has SHA-256 0d1673f09e61754fdf42248de1f90818285c3c67c9a5547d11968b72650d6923. The revised test has SHA-256 aa7597279509d375118ce515916c673315d6a8f50037edf69e7108fbe44b8010.
   Passed: The independent Swift replay checked 3,888 wheel combinations, 52,992 follow-up ticks, 32,768 mixed input sequences and 12 button-owner sequences. All passed. It reproduced six failures on the previous revision.
   Passed: Four separate reviews checked event order, integration history, recording outcomes and queue cost. Models covering 322,005, 33,501 and 55,320 sequences agreed with the second revision. Each model exercised different inputs.
   Passed: Direct swiftc linking of 21 source files succeeded without launching the app. Two existing deprecation warnings remain. Both installer scripts passed syntax checks. No installer ran.
   Evidence: The separate settings fixture could not write its temporary file before its mismatch check. No claim for that run, SwiftPM, actual device timing, simultaneous identical devices or real recording. A queued key during a physical hold may start recording after release on both versions. Track that separately.
   Creates: docs/plans/runs/verify-better-options-toggle-reconnects.jsonl
   Writes: docs/plans/runs/verify-better-options-toggle-reconnects.jsonl
   Writes: Sources/HIDDeviceMonitor.swift
   Writes: Sources/AppCoordinator.swift
   Writes: docs/plans/verify-better-options-toggle-reconnects.md

## Traps

- Queue the boundary before a disconnect callback can register a replacement. Preserve weak references and keep callbacks outside the lock.
- Keep saved model bindings, button owners, keyboard fallback and side button pairing unchanged. Simultaneous identical devices and native event timing remain open.
- Use only isolated Swift checks in disposable local scratch. No app, hardware, real settings, signals, system actions, installers or network.

/tier /Volumes/970/dev/better-options/docs/plans/verify-better-options-toggle-reconnects.md
