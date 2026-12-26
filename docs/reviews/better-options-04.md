# Better Options 0.4 review

**Local fixes verified on December 26, 2026.** All 15 recommendations were accepted and addressed. The original findings below describe the previous build. See the [verification record](#verification-after-fixes).
Local e13fa4d736cfb589bfd64dca30c867eeb0b389f8 to 540567559749bc54594e029e991b0d8d14e218fc. Clean seagrass branch aicoder88/pull. Main matches content with volume metadata and mode drift excluded. No pending source hashes.

Journey | Writer | Consumer and invariant | Cases for all four passes
---|---|---|---
Profiles | settings store | active app gets its saved buttons | switch, reload, old settings
Input | HID and event tap | one intended action | denial, duplicates, lock, scrolling
MX | controls and requests | matching device shows confirmed state | timeout, disconnect, retries
Window | coordinator | user sees current status | reopen, errors
Release | builder and updater | working app and accurate docs | fresh install, rollback, claims

Round one checkpoints
- Correctness inspected input release, profile activation, device identity and retry paths. Tap interruption and toggle loss reproduced by trace.
- History compared old HID callbacks, window polling, updater entry and pairing decisions. Prior checks did not cover interruption.
- Product traced menu, profiles, writes and status. Recheck reset, busy saves and quick switching.
- Speed counted polling, audio operations, wheel flushes and pairing state. No latency measurements. Simulated hardware reproduced model collision, empty states and busy save refusal. Compiled view model showed mediaPlayPause while store returned previousApp.
- Round two repeated high-risk paths from consumers. Inspect media key release decisions across profiles and the update refusal boundary.
- Round three challenged the media release, device protocol, switching and operation counts. Stopped at the three-round limit. Four independent Codex passes and four fresh follow-up reviewers ran GPT-6.3 Astra high. No prior holds surfaced. No local CLAUDE.md or matching 0.4 plan was present.

## Original verdict at 5405675

Hold release. All 15 items have high confidence in the listed code behavior. Frequency is unknown. Four high severity items concern microphone control, device targeting and update recovery. All 26 changed paths were considered, including the historical research, signing scripts and packaged output. Local origin/main last updated December 17. Account reachdrago@gmail.com. The running installation matches the checked executable by SHA-256.

## [Bug / Money / Security]

1. **High** [Sources/EventTapController.swift lines 104–108,211](/Volumes/970/dev/better-options/Sources/EventTapController.swift#L104) Back starts Handy. Losing the release during a tap interruption leaves recording on. HIDDeviceMonitor line 203 ignores zero unlike base lines 261–264. Restore matched physical releases and stop affected holds on tap loss.

2. **High** [Sources/AppCoordinator.swift lines 108–116,333–344](/Volumes/970/dev/better-options/Sources/AppCoordinator.swift#L108) Mute toggles Handy only in A. Switch to B and Mute no longer stops recording. Return to A to stop. End newly unbound toggles on activation while retaining real held buttons.

3. **Medium** [Sources/EventTapController.swift lines 133–149](/Volumes/970/dev/better-options/Sources/EventTapController.swift#L133) Volume Up passes in A. Release in mapped B after HID updates recency at HIDDeviceMonitor lines 194–196. Quartz suppresses the release. Pair repeats and releases by the original decision. No stuck key observed.

4. **High** [Sources/MXHardware.swift lines 330–347,353–380](/Volumes/970/dev/better-options/Sources/MXHardware.swift#L330) ThumbButtonDiverter passes model IDs at line 148. Simulated mouse B received the DPI command instead of A. Removing B hid A. Track individual devices and block ambiguous changes, including saved switches.


## [Integration / History]

5. **High** [scripts/update-local.sh lines 35–39,50–60](/Volumes/970/dev/better-options/scripts/update-local.sh#L35) Termination after replacing the plist leaves the service unloaded and the old binary with new metadata. Three separate installs lack interruption recovery. Stage and verify the bundle, swap atomically and restore the service on failure. Ordinary errors already attempt rollback.

6. **Medium** [scripts/mx-read-check/main.swift lines 12–18](/Volumes/970/dev/better-options/scripts/mx-read-check/main.swift#L12) Zero replies still gave one state. MXHardware lines 119–120 and 173–177 publish before sending and keep the error state. The diagnostic exits successfully. Require completed valid reads per device.

7. **Medium** [Sources/MXHardware.swift lines 256–272](/Volumes/970/dev/better-options/Sources/MXHardware.swift#L256) Legacy [0,0,3] produced Critical on external power for full. Slow charge [0,0,4] raised a low alert. Unified [24,2,0] with [15,2] capabilities ignores Low above 20%. Decode each format separately, honor charging and combine valid warnings. See local OpenLogi battery_status.rs lines 80–83 and 154–164.

8. **Medium** [Sources/MXHardware.swift lines 60–67,297–301](/Volumes/970/dev/better-options/Sources/MXHardware.swift#L60) Manual lighting keys can leave temporary mode 0x10. The command builder sent that hardware-only mode unchanged. Reread settings and map temporary to automatic while preserving other bits. See local OpenLogi backlight.rs in openlogi-hidpp lines 187–196 and openlogi-device write lines 57–65.


## [Product / Truth / Brand]

9. **Medium** [Sources/SettingsView.swift lines 70,192–198](/Volumes/970/dev/better-options/Sources/SettingsView.swift#L70) Menu reset at AppCoordinator lines 715–717 left mediaPlayPause visible while the store returned previousApp. Window polling was removed. Observe store changes including inherited rows.

10. **Medium** [Sources/HardwareSettings.swift lines 168–180](/Volumes/970/dev/better-options/Sources/HardwareSettings.swift#L168) During a DPI write, targets [1,2] appeared but canSwitch(1) was false. Save stays enabled. MXHardware lines 359–364 silently keep old slots and notice. Disable busy saves and explain refusals.

11. **Medium** [Sources/AppCoordinator.swift lines 611–624](/Volumes/970/dev/better-options/Sources/AppCoordinator.swift#L611) Choose a saved switch with keyboard absent during mouse dictation. HandyIntegration lines 114–121 stop recording before MXHardware lines 373–378 reject the switch. Validate first and disable unavailable choices.

12. **Low** [README.md lines 66–68](/Volumes/970/dev/better-options/README.md#L66) Loaded installs use the strict updater at scripts/install.sh lines 16–18. An ad hoc build pins its own hash. Applying that requirement to the distributed binary returned status 3. Preserve refusal and document signing recovery and migration separately from standalone use.


## [Bug / Money / Security continued]

13. **Medium** [Sources/EventTapController.swift lines 157–170](/Volumes/970/dev/better-options/Sources/EventTapController.swift#L157) Two opposite HID ticks before Quartz processing leave only the second direction at HIDDeviceMonitor lines 199–202. If only that direction is mapped, both native events are blocked. Match and consume each wheel tick once. The wider 200 ms cross-device risk predates this change.


## [Speed / Simplicity]

14. **Medium** [Sources/ThumbButtonDiverter.swift lines 75–78,203](/Volumes/970/dev/better-options/Sources/ThumbButtonDiverter.swift#L75) Every five minutes a full refresh sends 11 mouse and 10 keyboard reports with both fixture devices. Five missed lookups keep each busy for 6 seconds. Use two cached battery reads when idle and keep full discovery for connection, recovery and explicit refresh. Refresh visible settings and reread before writes.

15. **Low** [Sources/SideButtonPairing.swift lines 23,39–47](/Volumes/970/dev/better-options/Sources/SideButtonPairing.swift#L23) After moving dispatch to Quartz the passed-press timestamp has zero production readers. Every passed press still updates it and four test checks cover obsolete logic. Remove that state and test the actual late HID path while retaining per-button release pairing.

## Evidence and limits

All five check scripts passed in seagrass at the identical tip. The optimized macOS 13 build compiled. Shell syntax, diff whitespace and strict bundle signature passed. The optional diagnostic compiled. Compiled stdin fixtures proved items 4, 6 through 10 using simulated sessions or temporary settings. Other results use direct path tracing, operation counts and local signature verification. In-memory source mutations triggered the retain-count, profile lookup, immediate wheel, failed readback and override display assertions. The 10,000-event ownership test passed unmodified.

All four specialties inspected each journey in the table. Profiles and window persistence, input pairing, device readback and rejection were tested locally. Installation, interrupted recovery, activation order, shortcut delivery and real device behavior were inspected only. No real input injection, Bluetooth commands, service changes, signing, install or deployment. Web, payment, remote data and mail cases do not apply.

Rejected a remaining retain leak, unbounded request queue, shortcut encoding loss and ordinary mouse holds losing ownership solely on focus changes. No proof of a forced 16 ms minimum between audio writes, an actual audio stall, or wildcard Fn incompatibility on this keyboard. Six or more inline audio operations warrant timing with a slow driver before changing order. No proof of a regression from the pre-existing horizontal scroll timing window alone. The older menu reset is global. Its stale display is new. Local OpenLogi references under ~/Downloads/Better-Options-research/OpenLogi/crates document packet semantics, not results from this firmware.

Main volume exposes executable mode drift, AppleDouble files and Git warnings about metadata pack indexes. No source content differences or staged edits found before the report. Left these and unrelated local worktrees alone.

## Verification after fixes

All recommendations A were approved. Work started from main at 3952e97. Four independent GPT-6.3 Astra high reviewers checked closure across the original journeys. Three reviewed the first changes, followed by one fresh combined review after corrections. The final reviewer found no remaining instance of the original failures.

Items | Result and evidence
---|---
1, 2, 3, 13, 15 | Physical release and tap interruption end a matching mouse hold. Suppression survives until release or a fresh press. The button and MX checks covered early and late HID reports, media repeats, held versus toggled controls on app changes, and consumed wheel directions. The original 10,000-event ownership test still passes.
4, 10, 11 | Hardware commands use individual connection IDs. Saved pairs require unique identities. Checks covered two mice, duplicate serial numbers, disconnect, busy saves, refused switches and successful dispatch. Quick switch releases the hold only after the mouse request succeeds. Old slot-only settings need selection again.
5, 12 | The staged updater checks the original requirement, normalizes permissions, exchanges bundles atomically and checks service recovery. Six scenarios passed with the real macOS exchange on temporary files and a simulated service. These covered success, interruption during unload and after swap, startup failure, signature check failure and failed process verification with a retry. The README documents signature mismatch and recovery.
6, 7, 8, 14 | The MX check covered zero replies, malformed battery data, full, slow charge, percentage plus Low, temporary backlight mode, preserving fresh settings, two idle requests instead of 21, failed poll rediscovery and visible controls. The read-only diagnostic compiled. No Bluetooth device was queried.
9 | The offscreen settings test checked that a menu reset immediately refreshes an inherited row. The original settings and Handy recovery checks passed.

All six check scripts passed. Deliberate in-memory faults broke the expected checks for lost mouse releases, toggle handling, app reset, battery flags, poll recovery and lighting mode. The macOS 13 release build passed type checking and strict signature verification against the installed requirement. The signed executable in dist has SHA-256 1c346fff580696266cfcc9757920bde6a2155357ac3b9bce4354db0efbb91fd4.

The installed app remained unchanged. No live keyboard, mouse, dictation, privileged installation or actual login service tests ran. Physical input ordering and firmware behavior still need real use for confirmation. A forced kill or power loss can interrupt service recovery. The updater keeps the original bundle in a separate rollback location as well as a verified backup. No push or deployment.
