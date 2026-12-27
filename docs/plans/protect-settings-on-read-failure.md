# Protect Better Options settings after a read failure

Keep the original settings intact after a failed load. Use only fake settings in the checks.
One writer handles both changes together for audit findings B1 and B12.

| Part | Result |
| --- | --- |
| Settings store | Only a new file or a successfully loaded file can be saved. |
| Settings check | A failed comparison reports no settings content. |

1. DONE Keep the 0.2 format from `docs/plans/rebuild-v0.2-and-add-gvoice.md` and guard edits, resets and direct saves after a failed read or decode. [astra/high]
   -> verify: In a sandbox with a fake home and no network, run `sh scripts/check-settings.sh`. Compare bytes after failures and test first use, recovery, unknown names, repeat loads and a deliberate mismatch.
   Passed: On 2026-12-27 all 122 settings checks passed. The deliberate mismatch failed without printing the test data. Malformed files and denied reads kept their original bytes after edit, reset and direct save. The store returned standard macOS errors 259 and 257 without file contents.
   Revision: 093dfa35df67e028f6fbda3825cbe3fa7d44f346 plus the tracked changes with SHA-256 0fa066dbf6db7ed1bea1baf437758e6fc21614dbe2a632073b1940ac1d6a453b from `git diff --binary --full-index`.
   Evidence: The independent reviewer repeated all 122 checks, confirmed that the mismatch disclosed no content and verified that failed loads preserved the original bytes. A directory in place of the file produced error 256. The lead separately verified error 257 by denying read access to a valid test file.
   Evidence: The audit coordinator built the unchanged application sources offline with one Swift build job inside an OS sandbox. Both installer scripts passed Bash syntax checks. The MX and wheel simulations passed, including 10,000 events. The only change in the temporary test copy redirected its temporary file URL to the sandbox TMPDIR. No app or installer ran and no hardware was accessed.
   Writes: Sources/SettingsStore.swift
   Writes: scripts/check-settings.sh
   Writes: scripts/settings-check/main.swift

## Traps

- The app coordinator already restores the remapping toggle after a rejected save. Keep that callback.
- Do not use real settings, run the app, install anything or access hardware.

## Decisions

No change to the installers or the settings format.

/tier /Volumes/970/dev/better-options/docs/plans/protect-settings-on-read-failure.md
