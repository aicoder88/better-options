# Better Options local consolidation on 26 December 2026

Codex used the complete Claude review workflow with GPT-6.3 Astra at high effort. Git account reachdrago@gmail.com. The fetched origin/main was e13fa4d736cfb589bfd64dca30c867eeb0b389f8. The review included all 11 commits through bdd12993a6def5eda867d0434657dd5bb016c8ca and the repairs below. The installed app was running separately. The packaged binary was not replaced.

## Work preserved

The main checkout had 48 executable mode differences on ExFAT and 90 AppleDouble files. No unsaved source content differed. Local Git settings ignore these volume artifacts. The 15 Orca checkpoint comparisons contained only mode and AppleDouble differences from their parents. No stash or other local branch had unique source. The remote still pointed at the fetched base.

The 6.6 MB secondary checkout at /Users/macmini/orca/workspaces/better-options/seagrass was on aicoder88/pull at 540567559749bc54594e029e991b0d8d14e218fc, already in bdd1299. It had a clean index and worktree. Its only ignored files were 11 compiled Mach-O checks in .build. No open files, terminal, active agent, pinned card or Git lock. Orca reported inactive. The card still had its in-progress label. The main checkout is protected.

## Findings and repairs

All eight findings were confirmed with high confidence. Each entry describes the original trigger and the local correction.

### Bugs

1. High. [AppCoordinator.checkStartup](/Volumes/970/dev/better-options/Sources/AppCoordinator.swift#L73) attached Reset and Remapping before loading saved profiles. Both could persist defaults. The temporary menu now disables all commands and checks them before reporting success.
2. High. [Installer routing](/Volumes/970/dev/better-options/scripts/install.sh#L14) fell through to replacement when the existing service was stopped. The unloaded fixture reproduced the unsafe route. Partial installations now stop. Complete installations go through the checked updater.
3. High. [Physical button ownership](/Volumes/970/dev/better-options/Sources/HIDDeviceMonitor.swift#L111) used a shared model for dictation. Removing one of two identical mice could leave recording active. Preserve the connection identity across repeated registration, release its hold on disconnect and match releases by connection. Keep settings shared by model.
4. Medium. [Media events](/Volumes/970/dev/better-options/Sources/EventTapController.swift#L154) reused a single recent key even after release. Two different keys could overwrite one another. Consume a separate down report once per usage.

### Integration and user outcomes

5. Medium. [Momentary dictation](/Volumes/970/dev/better-options/Sources/AppCoordinator.swift#L381) could end a thumb hold after a profile change without restoring the normal gesture. Synchronize diversion on toggle.
6. Low. [Battery notifications](/Volumes/970/dev/better-options/Sources/MXHardware.swift#L416) repeated after reconnect. The reconnect assertion failed before repair. Remember the low period for a stable serial and separate devices when a serial is shared. Anonymous or ambiguous devices can only be tracked reliably during a connection.

### Speed and simplicity

7. Low. [Settings updates](/Volumes/970/dev/better-options/Sources/SettingsView.swift#L69) performed two binding refreshes for one edit. Use the existing save callback for all five paths, including recovery after failed writes.
8. Low. [Keyboard recovery](/Volumes/970/dev/better-options/Sources/AppCoordinator.swift#L168) could repeat full hardware discovery on password field unlock. Recover the thumb there and keep full discovery on wake. This avoids up to 11 mouse and 10 keyboard requests per unlock.

## Coverage and evidence

| Journey | Correctness | History and integration | User outcome | Cost |
|---|---|---|---|---|
| Input and dictation | Press, release, interruption, sleep | Prior stuck clicks and Handy recovery | Remap and pass through | Event ownership and wheel batching |
| Profiles and UI | Save, reset, failed write | Old settings and overrides | Reopen and inherit | Refresh count |
| Device controls | Discovery, timeout, readback | Serial identity and saved slots | Battery, switching and reconnect | Idle polling and unlock |
| Launch and update | Menu, service, rollback | Signing migration and older installs | Input grants and recovery | Startup and retry limits |

The earlier review through 05b39fb was revisited. A merged branch did not imply unsaved source. A shared model is valid for profiles, but cannot identify a physical hold. No evidence justified changing the volume timing, signing identity or device protocol. The first independent recheck found the duplicate registration and shared serial cases. Both were corrected.

The Swift debug build passed. The built executable reported menu=1 accessibility=1 monitoring=1 in its startup check. The settings, offscreen settings window, side button, Handy freeze, MX and wheel tests passed. Installer checks covered five routes and seven simulated update outcomes. Git diff whitespace checks passed. Git connectivity diagnostics were limited to AppleDouble metadata in Git directories.

No live device writes, signing changes, installed upgrade, Shortcuts registration test, or forced interruption of an installed app. Device and rollback tests use simulations. The debug startup result does not establish grants for a new signed build.

The final independent review added no findings. Orca removed the verified secondary checkout without force and deleted its merged branch. Git, Orca and the filesystem confirmed only main remained.
