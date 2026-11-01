# Better Options

Better Options is a small macOS menu bar app for remapping an `MX Master 3` / `MX Master 3 Mac`:

- Thumb wheel left/right -> system volume down/up
- Thumb (gesture) button -> Handy hold-to-talk dictation
- Back side button -> switch to the last used app (one Cmd+Tab)

## Run

```bash
swift build
.build/debug/BetterOptions
```

Or:

```bash
swift run
```

To build a normal macOS app bundle that is easier to grant in Accessibility:

```bash
./scripts/build_app_bundle.sh
open dist/BetterOptions.app
```

## Install

```bash
./scripts/build_app_bundle.sh
./scripts/install.sh
```

This installs `BetterOptions.app` to `/Applications` and registers a launch agent so it starts at login.

> **Note:** Builds are signed with a fixed local identity ("Better Options Local
> Signing", created 2026-09-12), so **Accessibility** and **Input Monitoring** now
> survive a reinstall. Before that, every build was ad-hoc signed, got a new
> signature, and macOS silently revoked both permissions — on 2026-09-10 that
> killed the thumb wheel for two days with the switches still showing as on.
>
> If `security find-identity -v -p codesigning` no longer lists that identity,
> the build script falls back to ad-hoc and prints a warning; then the
> permissions do have to be granted again, as described under Troubleshooting.

## Requirements

- macOS 13+
- **Accessibility** permission for `Better Options` (the app prompts for this automatically on launch)
- **Input Monitoring** permission (required for reading HID events from the mouse)
- Handy installed and running if you want the hold-to-talk remap

## A frozen Handy

macOS can pause Handy during a memory shortage and never wake it (2026-11-01). Better Options checks Handy's processor use every 15 seconds and restarts it after three checks with no change. It leaves a closed Handy closed. To test: `kill -STOP <Handy's process number>`, and a new Handy opens in about a minute. `scripts/check-handy-freeze.sh` checks the decision logic.

## Troubleshooting permissions

Rebuilding the app changes its ad-hoc code signature, which invalidates previously granted macOS permissions. If the app stops receiving mouse events after a rebuild:

```bash
# Reset stale TCC entries
tccutil reset Accessibility com.dgcode88.betteroptions
tccutil reset ListenEvent com.dgcode88.betteroptions

# Relaunch and re-grant both permissions when prompted
pkill -x BetterOptions
open dist/BetterOptions.app
```

Then go to **System Settings → Privacy & Security** and re-enable both **Accessibility** and **Input Monitoring** for Better Options.

## Notes

- Remapping only activates when a matching MX Master 3 device is connected.
- Holding the thumb button starts Handy recording; letting go stops it. The mouse normally types Cmd+Tab on that button with no release, so Better Options takes it over through Logitech's HID++ channel (`Sources/ThumbButtonDiverter.swift`) while it is bound, and hands it back when unbound, when Handy is closed, or on quit. Any hold-to-talk button Better Options sends Handy the same signal as `handy --toggle-transcription` (SIGUSR2) on press and again on release. No keys are faked, so Handy's own keyboard shortcut (Option+Space) keeps working on its own.
- Better Options swallows the raw Back button while it is bound, so switching apps doesn't also fire browser-back. Bound to dictation instead, it only swallows the click while Handy is running.
- Only the button that started a recording stops it, so two buttons bound to dictation can't cut each other off.
- The mouse forgets the thumb button takeover when it sleeps or reconnects, and then types Cmd+Tab again. Every 30 seconds and when the Mac wakes, Better Options asks the mouse whether it still has the button and takes it back if not.
