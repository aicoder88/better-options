# Better Options

Better Options 0.4 is a macOS menu bar app for the MX Master 3 Mac and MX Keys S Mac over Bluetooth. It works locally without Logi Options+.

## Controls

Open **Settings → Controls** from the mouse and keyboard menu. Existing bindings stay in place. On a new installation the thumb wheel adjusts volume, the gesture button holds Handy dictation open, and Back switches to the previous app. Forward and middle click pass through until assigned.

- Choose **All applications** for defaults. Choose a running app or use **Browse** for an installed app. Each profile saves only overrides. The arrow restores inheritance. **Default (Pass Through)** explicitly gives a control back to the app. A reset affects the selected device and profile. Wheel direction and sensitivity are global.
- Click **Shortcut…** beside any supported control and press a key combination. Escape cancels. Shortcuts replay physical key codes, so their text can vary with the keyboard layout. macOS can reserve shortcuts before the recorder sees them.
- The eight keyboard controls cover brightness, playback and volume. Fn lock changes which row functions are available. Handy uses hold-to-talk on mouse buttons and a toggle on momentary controls. The app preserves a held button’s release across profile changes. If an app change removes the key or wheel action that started a recording, Better Options stops that recording. A mouse hold also ends if macOS interrupts input.
- The first whole volume step responds immediately. Further ticks can share one audio change per 16 ms interval. Direction changes and sensitivity remainders stay separate.

## Devices

The menu shows battery readings. A low battery warning appears once per low period at 20% or when a device reports Low or Critical. Devices that supply coarse readings show a level. The app checks at connection, on wake and every five minutes and listens for battery reports. While Devices is closed, routine checks request battery readings only. Failed reads trigger discovery on the next check.

**Settings → Devices** reads available controls from the hardware. Refresh after changing a setting outside Better Options. DPI choices come from the mouse. SmartShift sets how fast the main wheel must turn to spin freely. The keyboard offers F-keys first, backlight power and the timeout after hands move away. The app reads settings back after a change. A missing reply means the write is unconfirmed.

**Easy-Switch** sends separate requests to the mouse and keyboard. Pair both devices with the destination computer first. Select the corresponding slot on each device. The slot numbers can differ. The app cannot verify which computer is paired. Use **Switch both devices** for a confirmed switch or save the pair for a one-click menu item. Switching disconnects input here and one request can succeed without the other. The physical switches always provide the way back. No pairing or host change happens automatically.

Identical models share button mappings. The Devices tab lists their hardware controls separately with a connection label. Choose the mouse and keyboard before selecting slots. Quick switch works only with the saved pair. Save your slots again after upgrading from the old slot-only format. Devices without a serial number need a new selection after reconnecting. If two devices report the same serial number, the app clears the ambiguous shortcut.

## Checks

Run each script with `sh`. The app build runs the button, MX and reconnect checks. The simulated-device tests never send commands to real devices.

- `scripts/check-mx.sh` checks event ownership, profiles, shortcuts, volume timing, battery warnings, device commands and readback.
- `scripts/check-toggle-reconnect.sh` checks dictation ownership and pending volume steps across holds and reconnects.
- `scripts/check-settings.sh` and `scripts/check-settings-window.sh` cover compatibility and window layout.
- `scripts/check-side-button.sh` and `scripts/check-handy-freeze.sh` cover button pairing and Handy recovery.
- `scripts/check-update.sh` checks atomic replacement, interruption and recovery using temporary files and a simulated login service.
- `scripts/mx-read-check/main.swift` is an optional read-only Bluetooth diagnostic. Compile it with SettingsStore, DeviceRegistry, MXHardware and ThumbButtonDiverter. It requires existing Input Monitoring access.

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

### Startup checks and Apple Development signing

The menu waits for the initial AppKit layout before attaching its icon and starting Bluetooth discovery. Run `sh scripts/check-startup.sh /Applications/BetterOptions.app --local-only` to check the menu and the installed local build’s input permissions. This mode reports missing Shortcuts registration separately. The app starts a temporary menu without remapping, sending hardware commands or requesting new access. The check uses Launch Services so terminal permissions cannot mask a denial.

The local certificate has no Apple Team ID. For Shortcuts registration, set `BETTER_OPTIONS_SIGNING_IDENTITY` to the approved Apple Development certificate fingerprint and use `sh scripts/build_app_bundle.sh --apple-development`. The separate build stays in `dist/AppleDevelopment/BetterOptions.app` outside Git.

The Apple build uses `com.dgcode88.betteroptions.apple` so macOS can keep the local app’s permissions intact. Both builds use the same settings file. If macOS lists both as BetterOptions.app, use Choose App and select the exact path above. Keep the existing login service label and executable path.

Before switching, check that build with `sh scripts/check-startup.sh dist/AppleDevelopment/BetterOptions.app`. A missing grant requires owner action in macOS Privacy & Security. Keep the existing app running until the new build passes. For an explicitly approved migration, `sh scripts/update-local.sh --apple-development` verifies the selected Apple identity and checks the candidate before unloading the old service. It checks both the installed permissions and the actual login process after startup. A failed post-install check invokes rollback. Use the same Apple identity for subsequent upgrades.

### If an upgrade refuses the signature

An existing, loaded login service uses the verified updater. The new bundle must satisfy the installed app’s signing requirement. An ad hoc build may require the exact previous executable. Granting permissions again cannot resolve a signature mismatch.

If the updater refuses a replacement, keep the working app installed. Restore the original signing identity and rebuild with it. If the installed build was ad hoc or the original identity is unavailable, the change requires a separate migration with a verified backup and fresh permission grants. Do not remove the signature check.

The updater verifies a staged copy, then exchanges the entire bundle in one operation. It retains the previous bundle and prints both recovery paths. If startup fails, it tries to restore and reload the old version. A forced kill or power loss can prevent service recovery. Check which bundle is installed and which service is running before retrying.

## Requirements

- macOS 13+
- **Accessibility** permission for `Better Options` (the app prompts for this automatically on launch)
- **Input Monitoring** permission (required for reading HID events from the mouse)
- Handy installed and running if you want the hold-to-talk remap

## A frozen Handy

macOS can pause Handy during a memory shortage and never wake it (2026-11-01). Better Options checks Handy's processor use every 15 seconds and restarts it after three checks with no change. It leaves a closed Handy closed. To test: `kill -STOP <Handy's process number>`, and a new Handy opens in about a minute. `scripts/check-handy-freeze.sh` checks the decision logic.

## Troubleshooting permissions

If a build falls back to ad-hoc signing, macOS may forget its permissions. Only reset permissions if the app stops receiving events and restoring the original signing identity does not help.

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

- Each binding uses the connected model. Two devices of the same model share one settings profile.
- Holding the thumb button starts Handy recording; letting go stops it. The mouse normally types Cmd+Tab on that button with no release, so Better Options takes it over through Logitech's HID++ channel (`Sources/ThumbButtonDiverter.swift`) while it is bound, and hands it back when unbound, when Handy is closed, or on quit. Any hold-to-talk button Better Options sends Handy the same signal as `handy --toggle-transcription` (SIGUSR2) on press and again on release. No keys are faked, so Handy's own keyboard shortcut (Option+Space) keeps working on its own.
- Better Options swallows the raw Back button while it is bound, so switching apps doesn't also fire browser-back. Bound to dictation instead, it only swallows the click while Handy is running.
- Only the button that started a recording stops it, so two buttons bound to dictation can't cut each other off.
- The mouse forgets the thumb button takeover when it sleeps or reconnects, and then types Cmd+Tab again. Every 30 seconds and when the Mac wakes, Better Options asks the mouse whether it still has the button and takes it back if not.
