# Protect Better Options settings after a read failure

Keep the original settings intact after a failed load. Use only fake settings in the checks.
One writer handles these steps in order because they share the store or device checks.

| Part | Result |
| --- | --- |
| Settings store | Only a new file or a successfully loaded file can be saved. |
| Settings check | A failed comparison reports no settings content. |
| Device controls | A held recording keeps its owner. Only valid switch slots reach the menu. |

1. DONE Keep the 0.2 format from `docs/plans/rebuild-v0.2-and-add-gvoice.md` and guard edits, resets and direct saves after a failed read or decode. [astra/high]
   -> verify: In a sandbox with a fake home and no network, run `sh scripts/check-settings.sh`. Compare bytes after failures and test first use, recovery, unknown names, repeat loads and a deliberate mismatch.
   Passed: On 2026-12-27 all 122 settings checks passed. The deliberate mismatch failed without printing the test data. Malformed files and denied reads kept their original bytes after edit, reset and direct save. The store returned standard macOS errors 259 and 257 without file contents.
   Revision: 093dfa35df67e028f6fbda3825cbe3fa7d44f346 plus the tracked changes with SHA-256 0fa066dbf6db7ed1bea1baf437758e6fc21614dbe2a632073b1940ac1d6a453b from `git diff --binary --full-index`.
   Evidence: The independent reviewer repeated all 122 checks, confirmed that the mismatch disclosed no content and verified that failed loads preserved the original bytes. A directory in place of the file produced error 256. The lead separately verified error 257 by denying read access to a valid test file.
   Evidence: The audit coordinator built the unchanged application sources offline with one Swift build job inside an OS sandbox. Both installer scripts passed Bash syntax checks. The MX and wheel simulations passed, including 10,000 events. The only change in the temporary test copy redirected its temporary file URL to the sandbox TMPDIR. No app or installer ran and no hardware was accessed.
   Writes: Sources/SettingsStore.swift
   Writes: scripts/check-settings.sh
   Writes: scripts/settings-check/main.swift

2. DONE Keep held recordings active during wheel and media key presses (B5), reject invalid saved switch slots (B8) and refuse triggers with multiple names without overwriting the file (B10). [astra/high]
   -> verify: In the same offline sandbox, exercise the coordinator methods with simulated inputs. Check both recording modes, slots 0 through 2 and invalid extremes on either device. Run the settings check with one unknown trigger and a malformed trigger, then compare the saved bytes after rejected changes.
   Passed: On 2026-12-27 the wheel and media key each ended a held recording before the fix. Both now preserve it until the original owner releases the button. Unowned taps still start and stop recording. All 14 saved slot cases passed. The largest integer previously reached the menu and overflowed on addition. Valid slots still display as 1, 2 and 3.
   Evidence: The Swift interpreter ran the actual hold, toggle, saved target and menu methods with fake external calls and in-memory device preferences. Three checks failed for a two-key trigger before the fix. All 128 settings checks now pass, including byte preservation and a single unknown name.
   Revision: 51ed72a638c1f985f019b7ec4cde1c4bf3355b00 plus the five Swift files below. Their combined diff with full Git object IDs has SHA-256 b22ceb7c8747c92e9f16cb1f4c05b2393d700b1dd5a546f525497d09c911a091.
   Evidence: The independent review and single-job offline build passed. The MX and wheel simulations passed, including 10,000 events. Only the temporary settings URL changed in the isolated test copy. Both installer scripts passed syntax checks without running.
   Writes: Sources/AppCoordinator.swift
   Writes: Sources/MXHardware.swift
   Writes: Sources/SettingsStore.swift
   Writes: scripts/settings-check/main.swift
   Writes: scripts/mx-check/main.swift

3. Check simulated MX feature discovery, outgoing commands and readback against fixed examples for the supported behavior (B13). [astra/high]
   -> verify: In an offline sandbox with fake preferences, run the MX checks on the unchanged app sources. Repeat with deliberate changes in memory to the host and DPI identifiers, a wheel command and the matching rule. Each altered case must fail for the intended reason.
   Passed: On 2026-12-27 the MX check compiled directly from this checkout and passed, including 10,000 simulated events. No temporary source changes were needed.
   Evidence: The old check passed all four altered cases. The new check rejected host 0x1815 and DPI 0x2202 during discovery, a wheel write ending in 1 instead of 0, and a matcher that ignored wheel thresholds. The unaltered control passed both times.
   Revision: 2260d0737b8f503b6fe521615ebf7ab6546f7a4d with MX check SHA-256 1d1ab74458d41557b0182bbb0d139333f84dc0fd6f82731427a80f049dc2a45d.
   Pending check: Independent review and replay before commit.
   Writes: scripts/mx-check/main.swift

## Traps

- The app coordinator already restores the remapping toggle after a rejected save. Keep that callback.
- Do not use real settings, run the app, install anything or access hardware.

## Decisions

No change to the installers or the settings format. The MX examples record current behavior. A simulation cannot certify a hardware specification.

/tier /Volumes/970/dev/better-options/docs/plans/protect-settings-on-read-failure.md
