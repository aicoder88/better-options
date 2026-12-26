# Decisions

## 2026-12-26: Apple build installed on the Mac mini

Both Accessibility and Input Monitoring passed before and after the switch. The login process registered with Shortcuts and started without a recursive layout warning. The read-only hardware check received replies from the MX Master 3 and MX Keys S. Future updates on this Mac should use the approved Apple Development identity and the `--apple-development` flag for both build and update. The previous installation is backed up in `~/.claude/archive-2026-08/BetterOptions-20261226-131725.app`.

## 2026-12-26: Separate app identity for the Apple build

The owner approved a separate app ID after macOS rejected the new signature under the existing ID. Use `com.dgcode88.betteroptions.apple` for both the bundle and its signature. Preserve the local ID and its permissions. The launch agent still starts the same executable in Applications.

## 2026-12-26: Apple Development signing depends on input access

The owner approved testing the Apple Development certificate for Better Options and keeping the working version if mouse or keyboard access fails. macOS accepted the Apple Team ID for Shortcuts. Launch Services reported neither Accessibility nor Input Monitoring for that signature. The original local signature retained both grants. Keep the two builds separate until a fresh check confirms both permissions for the Apple-signed copy.

The explicit migration verifies the selected Apple certificate on both copies and checks the service after launch. A normal local update still requires the installed signing identity.

## 2026-09-12 — Builds are signed with a fixed local identity, not ad-hoc

Every build used to be signed ad-hoc (`codesign --sign -`), which gives the app a
new signature each time. macOS pins Accessibility and Input Monitoring to the
exact signature it approved, so each reinstall silently cut the app off from the
mouse while both switches still looked on. That is what stopped the thumb wheel
working on 2026-09-10.

A self-signed code signing certificate, "Better Options Local Signing", now lives
in the login keychain and is trusted for code signing in the machine's admin
trust domain. `scripts/build_app_bundle.sh` signs with it by hash, and warns and
falls back to ad-hoc if it is missing. The designated requirement is now
`identifier "com.dgcode88.betteroptions" and certificate root = H"91cec2..."`,
which stays the same across builds.

Reverse if: the certificate is lost, or the app ever needs a real Apple Developer
identity for distribution. Then generate a new identity, put its hash in
`BETTER_OPTIONS_SIGNING_IDENTITY`, and grant both permissions one more time.

## 2026-10-04: Side button drives Handy, not GVoice

Drago moved dictation from GVoice to Handy and GVoice was removed from the Mac.
The side button now sends Handy SIGUSR2 on press and again on release, the
signal Handy itself documents for `--toggle-transcription`. GVoice's socket
connector and its check were deleted. Saved bindings named `gvoicePTT` or
`wisprPTT` still mean dictation, because push-to-talk matches any name ending in
`PTT`. The settings file on this Mac was switched to `handyPTT`; its old copy is
`settings.json.bak-before-handy-2026-10-04` beside it.

Reverse if: Handy drops the signal, or a missed release leaves it recording
often. Then bind the button to Handy's keyboard shortcut instead.

## 2026-10-19: Thumb button dictates, back button switches apps

The thumb (gesture) button now drives Handy hold-to-talk, taken over through
HID++ (feature 0x1B04, control 0xC3) so it reports press and release. The back
button now sends one Cmd+Tab. Handy's own shortcut is Option+Space, never a
mouse button: Handy listening to the same button as Better Options made the
two flip recording on and off against each other.

Reverse if: the thumb button stops reporting holds after a mouse or macOS
update. Then put dictation back on the back button.

## 2026-10-20: A side-button press does one thing

When the Mac's click beats the mouse's own report of it, the click goes to the
apps (a browser Back) and the button's action stays quiet for that press. It
used to do both. Each side button keeps its own press/release pairing, so one
button held over another can no longer leave either stuck down.
`scripts/check-side-button.sh` runs before every build.

Reverse if: the back button often acts as browser Back instead of switching
apps. Then the mouse's report is usually late, and the press needs deciding
by button number instead of by the report's timing.
