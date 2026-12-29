# Handy dictation on this Mac, 29 December 2026

Better Options 0.4 was rebuilt from 0740879 and installed with the previous Apple identity. The remote branch had no newer commits. Handy already matched the stable release at https://github.com/cjpais/Handy/releases/tag/v0.10.3. The settings below belong to Handy on this Mac. The Better Options installer leaves them alone.

## Earlier fixes

- 4 October. Better Options started sending Handy a toggle signal at each button edge.
- 1 November. A watchdog added recovery when Handy stopped using CPU.
- 17 December. Better Options distinguished the main process from temporary workers and kept the thumb button assigned across worker exits.
- 23 December. Handy 0.10.3 kept the input open for 30 seconds after use. Voice detection was disabled and the shortcut handler changed.
- 24 December. The handy_keys handler returned after missed Command+Space presses.
- 29 December. The local Better Options changes retained the signal on press and release. Handy handles Command+Space independently. The recorded keyboard starts went through Handy itself.

## Missing beginnings

Handy closed the stream after 30 seconds. On the 10:00:17 UTC press, opening it took 202 ms before capture started. The recorder reported first audio 72 ms later. With an already open stream at 10:00:20, the start action took 1.84 ms and the first audio arrived after 60 ms. Delivery time includes buffering and does not measure lost speech. The 20 starts without an intervening stream initialization had a median first delivery of 60 ms. No capture overflow appeared in the log.

Enabled always_on_microphone with owner approval. Handy now opens the device at startup. Core Audio confirmed live input beyond the old timeout. The orange microphone indicator stays on. Handy recorder 0.1.2 discards idle audio. It cannot rewind to recover words spoken before the start signal. The extra recording buffer applies at stop only. Kept voice detection off, the selected microphone, model and shortcuts unchanged.

A local synthetic file returned all nine words including “Seven red apples”. This checks the model on a complete file. It cannot establish why a particular warm recording missed words. If it recurs, compare the start of that saved clip in Handy History with its transcript. An intact opening points to live recognition. A clipped recording points to capture timing.

## Old clipboard text

Handy restored old text 60 ms after queuing Paste. A private macOS pasteboard reproduced stale text with a 150 ms reader. Enabled reliable_paste. The same test using promised text returned the transcript, restored the previous text after the read and preserved a newer copy in a separate ownership test. This exercised the macOS mechanism in isolation. No keys went to a live editor.

Handy waits for a text request and 200 ms of quiet. Another clipboard reader can trigger the receipt and there is an eight-second timeout. If publication fails Handy falls back to timed paste. Check for a reliable paste warning if this returns.

## Verification

Run `swift scripts/check-handy-dictation.swift` on this Mac after at least 31 idle seconds. It checks the saved settings and queries Core Audio for Handy input without recording. The signed startup, button, MX, wheel, freeze, settings, settings window and updater checks passed. The two original setting values are in /Users/macmini/.claude/archive-2026-08/Handy-20261229-110420-dictation.json.

Source for the recording and paste behavior is at https://github.com/cjpais/Handy/tree/v0.10.3/src-tauri/src and https://docs.rs/crate/handy-recorder/0.1.2/source/src/capture/delivery.rs.
