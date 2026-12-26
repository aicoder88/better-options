# Better Options on the Mac mini | 26 December 2026

**Keep Better Options in Swift.** The most important problem is a confirmed memory leak when the app lets ordinary input pass through. The working fix in an isolated test changes how the app returns an event. A rewrite would still have to obey the same macOS ownership rules.

<https://github.com/AprilNEA/OpenLogi> is the strongest replacement if broad device control matters more than the current dictation behavior. Mos (<https://github.com/Caldis/Mos/blob/35ce46c/README.enUS.md>) is the most useful Swift reference for mouse features. Neither has demonstrated better memory use or response time on this Mac.

This is a research report against Better Options `e13fa4d`. The app, permissions, mouse settings and keyboard settings are unchanged. Only Better Options test code ran. No competing driver ran alongside it.

## What the measurements show

| Measurement | Result | Meaning |
|---|---:|---|
| Installed Better Options 0.3 executable | 1,312,032 bytes | Matches the executable in dist byte for byte. The installer uses a development version. |
| Optimized Swift, speed preference | 564,800 bytes | 357,824 after removing information used by debugging tools |
| Optimized Swift, size preference | 553,744 bytes | 309,552 after removing information used by debugging tools, about 76% below installed |
| Running app after about 6.5 days | 305.7 MiB footprint | macOS reported about 300 MiB compressed and only 7 to 9 MiB resident across samples. These counters overlap. |
| Processor use | 841 CPU seconds in about 563,000 seconds | About 0.15% of one core averaged across that period. Short idle samples rounded to 0.0%. |
| Events and related data still in memory | 241,093 CGEvent, 241,091 CGSEventAppendix and 595,080 HIDEvent | The three classes alone account for about 145 MiB. This count does not establish how much total memory a fixed app would save. |

The object counts come from macOS `heap`, with footprint and CPU cross-checks from `vmmap -summary`, `top` and `ps`. A second memory sample showed the same event counts. There is no measured daily growth rate. Compressed pages explain why a small resident-memory number can hide a large problem.

Size tests used Apple Swift 6.3.3, the same 19 Swift files, ARM64 macOS 13, all files optimized together and either `-O` or `-Osize`, followed by `strip -S -x`. These are standalone executable sizes before final app signing. They do not predict RAM savings. For distribution I favor a release build, keeping symbols separately and signing last with the existing identity. The speed-oriented build costs only about 48 KB more after stripping. No speed winner was established.

## Why memory grows

EventTapController.swift ([/Volumes/970/dev/better-options/Sources/EventTapController.swift](/Volumes/970/dev/better-options/Sources/EventTapController.swift)) returns the original event with `Unmanaged.passRetained(event)` at 11 sites, including normal vertical scrolling, unrelated media keys and mouse clicks. Apple’s rules for returning input events (<https://developer.apple.com/documentation/coregraphics/cgeventtapcallback>) and the installed SDK’s CGEventTypes.h say the caller already owns the incoming event. The app keeps an extra reference after macOS releases its own.

I compiled the original code that handles input and ran it in a test instead of starting the app. The test created one vertical scroll event, used a monitor with no matched device, passed the same event through 10,000 times, checked that the original event came back every time and counted the references to it before and after. No event was posted. The second build changed only the return ownership in the controller.

| Isolated test | Extra references after 10,000 calls |
|---|---:|
| Current app code | 10,000 |
| Original event returned with `Unmanaged.passUnretained(event)` | 0 |

Apply that rule to the original event only. Suppressed events still return nil. A newly created replacement needs its own ownership transfer. LinearMouse makes that distinction (<https://github.com/LinearMouse/LinearMouse/blob/e3f820e/LinearMouse/EventTap/EventTap.swift#L46-L80>). The result confirms one leak without assigning the full footprint to it. A useful test for future versions compares event counts after repeated scrolling and quiet periods. The counts should settle instead of rising with every pass-through. The installed build has not had this fix or a long-duration retest.

## Where speed matters

- **Thumb-wheel response.** AppCoordinator ([/Volumes/970/dev/better-options/Sources/AppCoordinator.swift](/Volumes/970/dev/better-options/Sources/AppCoordinator.swift)) deliberately waits 30 ms to group ticks. It draws the volume display once but calls the audio code ([/Volumes/970/dev/better-options/Sources/MediaKeySender.swift](/Volumes/970/dev/better-options/Sources/MediaKeySender.swift)) for every step. A five-step flick can repeat device discovery and volume changes five times. Prefer an immediate first whole step and combine the remaining same-direction volume changes into one adjustment per screen refresh, within the volume limits. Keep the existing sensitivity remainder, reversals, mute behavior and media-key fallback. Preserve one app switch per flick. Measure first audible change and missed reversals. The 30 ms is a scheduled delay, not measured end-to-end lag.
- **Input filtering.** HIDDeviceMonitor ([/Volumes/970/dev/better-options/Sources/HIDDeviceMonitor.swift](/Volumes/970/dev/better-options/Sources/HIDDeviceMonitor.swift)) gets the device ID before deciding whether the input matters. KnownDevice.id ([/Volumes/970/dev/better-options/Sources/DeviceRegistry.swift](/Volumes/970/dev/better-options/Sources/DeviceRegistry.swift)) rebuilds a string each time. In three optimized runs of 200,000 calls for MX Master 3, computing it cost 886 to 904 ns per call, compared with about 4 ns for a stored string. Cache it at connection time and reject unrelated input early. This is a small saving per report. The test measured string work only.
- **Reliability.** The monitor asks macOS for input in two places, once for all devices and again for each device. Count duplicate reports before removing either. The 15-second Handy check and 30-second button recovery solve known failures. Keep recovery until wake, unlock, reconnect and Handy restart tests pass. The two-second settings refresh already stops when the window closes. Device-change notifications could replace it.

## Upgrade or replace

| Choice | What it offers | Decision for this Mac |
|---|---|---|
| Better Options in Swift | 3,817 lines, no external Swift package dependencies, existing permission identity and dedicated Handy behavior | Best fit for your daily controls. Fix the leak and keep the small native app. |
| OpenLogi (<https://github.com/AprilNEA/OpenLogi/tree/de4fc41>) | Rust, macOS 13+, mouse and keyboard settings, per-app bindings, held shortcuts, action ring, DPI, SmartShift, battery, Fn lock and backlight controls on supported devices | Best full replacement candidate. The project already supplies a Rust background service, settings window and command-line tool. Prefer evaluating it over writing another driver if the goal expands to many models or operating systems. |
| Mos (<https://github.com/Caldis/Mos/tree/35ce46c/Mos/Logi>) and LinearMouse (<https://github.com/LinearMouse/LinearMouse/tree/e3f820e>) | Mos has native Logitech button support over Bluetooth and receivers, smooth scrolling and app overrides. LinearMouse has useful device rules and event handling. | Strong Mac references for expanding the current app. Neither demonstrated the whole dictation and keyboard workflow. |
| Mouser (<https://github.com/TomBadash/Mouser/tree/7bd6737>) | Mouse diagrams, gesture swipes, wheel actions and DPI presets | Strong mouse interface. Its macOS memory investigation (<https://github.com/TomBadash/Mouser/blob/7bd6737/MEMORY_LEAK_PLAN.md>) describes a separate leak when returning input events. No verified memory advantage or full keyboard replacement. |
| logi-mx (<https://github.com/RAprogramm/logi-mx/tree/5c6070b>) | Rust, checks on the format of Logitech messages, gesture recognition, benchmarks and tests that limit allocations | Its code for sending keystrokes (<https://github.com/RAprogramm/logi-mx/blob/5c6070b/daemon/src/inject.rs>) uses Linux evdev and uinput. The benchmarks (<https://github.com/RAprogramm/logi-mx/blob/5c6070b/BENCHMARKS.md>) cover individual operations. They cannot establish Mac app speed or memory use. |
| Solaar (<https://github.com/pwr-Solaar/Solaar/blob/e7304c4/docs/installation.md>), LogiOps (<https://github.com/PixlOne/logiops/tree/d3a6685>) and Logitune (<https://github.com/mmaher88/logitune/tree/c09ee7b>) | Logitech protocol, receiver, profiles and hardware-control examples | Solaar documents that Mac rules and button diversion do not work. The other two target Linux. |

GitHub release metadata listed a 24.29 MB OpenLogi v0.9.0 ARM64 disk image (<https://github.com/AprilNEA/OpenLogi/releases/tag/v0.9.0>), a 63.19 MB Mouser v3.7.4 Apple silicon ZIP (<https://github.com/TomBadash/Mouser/releases/tag/v3.7.4>) and a 7.13 MB LinearMouse v0.14.0 disk image (<https://github.com/LinearMouse/LinearMouse/releases/tag/v0.14.0>). These are compressed downloads. They cannot be compared directly with a single executable or used to infer running memory. Source snapshots can include changes since a release.

**What would change the recommendation?** OpenLogi would need to handle both exact devices and match everyday behavior in a one-driver-at-a-time trial. The thumb must start recording immediately, stop on release and never stop a new Handy session after a restart. A closed Handy must stay closed. Back must switch apps without also navigating a browser. The volume wheel, independent Option+Space shortcut, keyboard mappings, sleep and unlock recovery must all survive. Compare memory growth and response time under the same workload.

OpenLogi supports held shortcuts. I found no built-in support for Handy or its recording signal in its Rust source. Better Options ([/Volumes/970/dev/better-options/Sources/HandyIntegration.swift](/Volumes/970/dev/better-options/Sources/HandyIntegration.swift)) signals a verified Handy process, checks for freezes and handles a changed process during a hold. A keyboard shortcut could approximate part of that workflow. It would need testing because the current implementation deliberately avoids two listeners toggling the same recording.

Rewriting in Rust would still require Mac event ownership, permissions, a settings interface and recovery logic. The present evidence favors keeping Swift. A small Rust protocol library becomes attractive if a second platform or extensive shared device support justifies the integration cost.

## Features worth adding for the connected hardware

macOS reported both devices over Bluetooth Low Energy. Better Options already offers two wheel directions, a side button, the gesture button and eight keyboard media or brightness controls. Its model-based IDs and fixed action list limit expansion.

| Value | Feature | Specific fit |
|---|---|---|
| Highest | App-specific shortcuts and separate Back, Forward and middle-click actions | Keep dictation global. Allow browser navigation in a browser, previous app elsewhere, and horizontal scrolling in spreadsheets. Save only overrides. Remember the action and device from press through release even when focus changes. Avoid a tap-versus-hold delay on the dictation button. |
| High | Battery and connection status for both devices | Show last known charge, stale readings, and whether the thumb button is active or blocked. Prefer device notifications with occasional refresh. Report a coarse level when that is all the device supplies. |
| High | Mouse speed presets and automatic wheel mode | This MX Master 3 Mac is `0xB023`. The matching OpenLogi mouse capture (<https://github.com/AprilNEA/OpenLogi/tree/de4fc41/fixtures/devices/mx-master-3-001>) lists battery 0x1000, adjustable DPI 0x2201 and SmartShift 0x2110. Offer ratchet and free-spin controls after reading capabilities. Enhanced 0x2111 force controls are absent from this capture. |
| Conditional | Fn lock, backlight timeout and more keyboard shortcuts | This MX Keys S Mac is `0xB37C`. The MX Keys S capture (<https://github.com/AprilNEA/OpenLogi/tree/de4fc41/fixtures/devices/mx-keys-s-001>) is `0xB378`. Its battery 0x1004, backlight 0x1982 and Fn 0x40A3 are leads only. Disable unsupported controls and verify settings by reading them back. |
| Conditional | One switch for both devices | Useful with multiple computers. CleverSwitch (<https://github.com/MikalaiBarysevich/CleverSwitch/tree/fb8390c>) shows the idea. The mouse capture contains ChangeHost 0x1814 without HostsInfo 0x1815. Never infer the paired computer names or assume slot numbers match. Keep physical switching available. |

The most reusable idea from OpenLogi’s device handling (<https://github.com/AprilNEA/OpenLogi/blob/de4fc41/crates/openlogi-agent-core/src/capture_plan.rs>) is to tie every action to the device that produced it. A single shared Logitech connection per device can handle feature discovery and replies, with the current thumb-button recovery preserved. Keep model defaults for existing settings. Recorded replies like OpenLogi’s would allow testing offline without changing the user’s devices.

## Download inventory

I searched GitHub repository descriptions, topics and READMEs for Logitech MX, MX Master, MX Keys, Logitech Options, HID++ and Mac remapping. I treated 300 stars as the cutoff for popular relevant results and included smaller projects for specific features. This is a selected set of alternatives and supporting utilities. Unrelated gaming peripherals, cameras and general keyword matches were excluded.

All 29 public source snapshots were cloned with one commit of history into [/Users/macmini/Downloads/Better-Options-research](/Users/macmini/Downloads/Better-Options-research), about 688 MiB. I verified the origin, checked-out revision and tracked files for each. Stars are approximate GitHub API counts at lookup time. The comparison above draws on the leading projects. The remaining projects are references, without a full review or runtime test.

| Repository | Stars | Commit | Relevance |
|---|---:|---|---|
| <https://github.com/AprilNEA/OpenLogi> | 27674 | `de4fc41` | Full Mac replacement candidate. Mouse and keyboard control. |
| <https://github.com/Caldis/Mos> | 22227 | `35ce46c` | Mac scrolling and Logitech button handling. |
| <https://github.com/noah-nuebling/mac-mouse-fix> | 11392 | `fc5f857` | Mouse gestures and motion feel. |
| <https://github.com/pwr-Solaar/Solaar> | 9667 | `e7304c4` | Device settings and receiver reference. Limited Mac support. |
| <https://github.com/krisgfx9/Wireless-Device-Battery-Monitor> | 8553 | `c46ba83` | Windows battery reporting. Local folder krisgfx9-battery. |
| <https://github.com/LinearMouse/LinearMouse> | 7383 | `e3f820e` | Mac event ownership, pointer tuning and app rules. |
| <https://github.com/TomBadash/Mouser> | 5467 | `7bd6737` | Mac mouse mapping, diagrams and gestures. |
| <https://github.com/PixlOne/logiops> | 4426 | `d3a6685` | Linux button and wheel configuration. |
| <https://github.com/OpenMouse-Project/openmouse> | 3680 | `2cae3a0` | WebHID device configuration. No verified MX workflow here. |
| <https://github.com/libratbag/libratbag> | 2627 | `f77322f` | Linux device and protocol reference. |
| <https://github.com/ferloom/Wireless-Device-Battery-Monitor> | 2485 | `ed29295` | Windows battery display in Rust. |
| <https://github.com/archagon/sensible-side-buttons> | 2143 | `f24c0ce` | Mac navigation behavior. |
| <https://github.com/Qetesh/logi-options-plus-mini> | 1895 | `cd6d452` | Customizes Logitech’s installer. Still needs Options+. |
| <https://github.com/thealpa/SaneSideButtons> | 748 | `459c703` | Mac side-button behavior. |
| <https://github.com/wushuai0802/myfinder-device-battery> | 724 | `43ea590` | Battery reporting across connection types. |
| <https://github.com/mmaher88/logitune> | 692 | `c09ee7b` | Linux app profiles and device controls. |
| <https://github.com/andyvorld/LGSTrayBattery> | 607 | `5d730a9` | Battery tray utility. |
| <https://github.com/marcelhoffs/input-switcher> | 587 | `5e300da` | Host switching on Windows and Linux. |
| <https://github.com/treeder/logitech_unifier> | 363 | `06f0290` | Legacy Linux receiver pairing. |
| <https://github.com/alberti42/Volume-Control> | 290 | `96142ed` | Mac volume control and on-screen feedback. |
| <https://github.com/JuhLabs/juhradial-mx> | 184 | `0681775` | Linux radial actions and MX Keys S support. |
| <https://github.com/MikalaiBarysevich/CleverSwitch> | 141 | `fb8390c` | Coordinated keyboard and mouse switching. |
| <https://github.com/qu1ncky/BatteryTray> | 129 | `6df64dd` | Menu bar battery reminders. |
| <https://github.com/Mason363/Tactile> | 120 | `0d8f8fb` | Haptic feedback on supported devices. |
| <https://github.com/Scorpio3310/scrollio> | 89 | `0d6ccce` | Per-app scroll and shortcut preferences. |
| <https://github.com/coddingtonbear/logitech-flow-kvm> | 84 | `b604088` | Multi-computer switching. |
| <https://github.com/weldonfisher/HapticMaster> | 80 | `50b7047` | Haptic ideas. No verified benefit on this mouse. |
| <https://github.com/nictonus/mxoptions> | 45 | `3ba7f2c` | Linux MX settings and action ring. |
| <https://github.com/RAprogramm/logi-mx> | 7 | `5c6070b` | Requested Rust driver. Linux only. |

Recap: Keep Better Options in Swift. The leak fix passed an isolated test. The installed app is unchanged. Nothing was pushed.
