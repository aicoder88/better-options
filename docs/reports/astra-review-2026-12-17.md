# Astra 6.3 (high) review of commit 0cfa5ce, 2026-12-17

- **fixed** | Worker notifications no longer displace a verified, live Handy process.
- **fixed** | Button presses and freeze checks now target the same Handy process.
- **fixed** | Every signal rechecks process start time for PID reuse, including the delayed forced stop. A small gap remains between checking and sending.
- **fixed** | Invalid PIDs, zombies and exiting processes are rejected even if macOS still lists them.
- **fixed** | Releasing an old hold cannot start a recording in a replacement Handy session.
- **fixed** | During a freeze restart, the button stays reserved and ignores presses until the restart finishes.
- **fixed** | Every 15-second poll corrects `isWanted` even when Handy’s running state stays unchanged.
- **fixed** | Wake and keyboard unlock clear missed releases so the next press works.
- **fixed** | The mouse handler ignores late presses when disabled and reads only complete button codes.
- **not-a-problem** | The original timer and workspace notifications already run on the main thread. The relaunch now updates state there too.
