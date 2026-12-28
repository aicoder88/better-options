# Verify Better Options installation and local checks

Keep the two installers and app behavior unchanged. The second step follows the first. They share only this worksheet.

1. DONE Cover first installation and update staging in the update check (B15). [astra/high]
   -> verify: Read installer commands as data. Remove and change required commands in memory. Verify that each mutation fails, the unchanged scripts pass and the existing rollback checks remain intact.
   Evidence: The original check missed three first-install actions and seven update staging actions. The first repair passed 53 fault checks. Independent review found nine more faults it missed. I reproduced all nine and found that two detached launch agent documents also passed.
   Evidence: The next check rejected 76 faults. A second review exposed seven more. A log message could interrupt a guard. The updater could select the wrong argument, default to migration, stop early or change the source before backup. The property list reader accepted an invalid root and an extra element. I reproduced all seven.
   Passed: On 28 December 2026 the previous check rejected 314 distinct faulty inputs in 327 trials. All ten good controls passed. They included harmless logging, comments, whitespace, equivalent boolean syntax and reordered keys. The check validates the XML tree and types, accepts log lines only at known statement boundaries and checks the ordered update phases through staging.
   Evidence: Ran sh scripts/check-update.sh --contract-only and sh -n with no network. The seven rollback cases remain byte-identical. No installer or transaction ran. Login-user access and actual service behavior remain outside this check. Changes to required command forms need review.
   Passed: A later review found three incorrect passes because the text reader converted CRLF to LF. Reading the script bytes directly now rejects a changed line ending on either copy command or the closing PLIST line. The unchanged scripts passed. Only the two input reads changed.
   Revision: 7d11337beb with check SHA-256 4112fd213d6329dd81f54b3a77a29dffc8e940fa09709cf2bd1061fda8814c2c.
   Writes: scripts/check-update.sh
   Writes: docs/plans/verify-better-options-install-and-checks.md
   Creates: docs/plans/verify-better-options-install-and-checks.md

2. DONE Share the settings test fixture and helpers (B26) and the four local compiler wrappers (B27). [astra/high]
   -> verify: Compare exact fixture bytes, arguments, executable names, success and failure output, settings mismatch and both Swift input lists. Type check the window inputs without running a window.
   Passed: On 28 December 2026 all eight compiler argument comparisons matched the originals after accounting for the shared Swift file in the two settings checks. The 63 repeated fixture, helper and result lines agreed before extraction. Both executable checks preserve their own state.
   Evidence: Ran sh scripts/check-settings.sh with an isolated home, compiler cache, scratch path and no network. All 134 checks passed. Forced mismatch exited 1 without the marker. Injected failures in both assertion helpers reported both names and exited 1. Standard output hashes matched the original settings, freeze and side-button runs.
   Evidence: The installed Swift frontend accepted all eight window inputs with the original warnings at HardwareSettings.swift lines 217 and 218. No window or device ran. All changed shell scripts passed sh -n.
   Revision: 7d11337beb with SHA-256 c1dde4522ed481eab05f063ec2fdc932df09d31aa0d4919ed04b01001d3095a7 over sorted relative paths, tabs, SHA-256 values and newlines for the eight shared-check files.
   Writes: scripts/check-handy-freeze.sh
   Writes: scripts/check-settings-window.sh
   Writes: scripts/check-settings.sh
   Writes: scripts/check-side-button.sh
   Writes: scripts/settings-check/main.swift
   Writes: scripts/settings-window-check/main.swift
   Creates: scripts/SettingsCheckSupport.swift
   Writes: scripts/SettingsCheckSupport.swift
   Creates: scripts/check-common.sh
   Writes: scripts/check-common.sh
   Writes: docs/plans/verify-better-options-install-and-checks.md

## Traps

- No installer, device, app or window may run. Leave signing and access policy unchanged.
- Keep the settings override, synthetic mismatch check, separate scratch locations, hosted callbacks and independent saved-state assertions.
- Keep the device check separate.

/tier /Volumes/970/dev/better-options/docs/plans/verify-better-options-install-and-checks.md
