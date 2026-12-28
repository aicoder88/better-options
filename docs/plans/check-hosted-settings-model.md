# Check the settings model hosted by Better Options

Keep the existing test fixture, window, layout checks and saved-state checks. Only the test and this worksheet may change.

1. DONE Exercise the hosted model and its callbacks before any selection refresh (B11). Compare ordered identifiers, reuse the first independent reload and share one disconnected model without replacing listeners (B30). [astra/high]
   -> verify: Compare assertion sites before and after the edit. Use inert callback counters for listener ownership and independent changes to the expected sequence for ordering checks. Parse the Swift files without running the app or test. Record independent type checking separately.
   Passed: On 2026-12-28 the Swift parser accepted the test, view and controller separately without diagnostics. The whitespace check passed. No app, window or Swift test ran.
   Evidence: The test now obtains the model from the hosting view. It checks disconnect, reconnect and reset before another selection can refresh the model. The number of assertion sites rose from 50 to 56. Explicit extra models fell from five to two, and store loads fell from seven to six. Distinct states still have separate reloads.
   Evidence: An inert count of callback assignments found six replacements before the change and none after it. Both hosted listeners remain assigned. The fixed lists matched the declarations for six mouse controls, eight keyboard controls and eleven actions. A separate sequence comparison detected all 75 simulated swaps, omissions and substitutions.
   Evidence: Each reset now starts with a verified edit. A separate reload checks that the window reset saved the wheel default. Independent review accepted the valid control and detected all 13 incorrect controls.
   Evidence: The isolated Swift frontend type check passed on all seven inputs. The existing warnings at HardwareSettings.swift lines 217–218 were unchanged. Runtime window behavior remains unverified.
   Revision: d70a54c1b146dff00a5800c02c3c953e97094cb2 with test file SHA-256 a8f5d4879e409f63b4251cb6cec7dbe90c81585eb95a6bfae627419d4c1e25f9.
   Writes: scripts/settings-window-check/main.swift
   Writes: docs/plans/check-hosted-settings-model.md

## Traps

- Each model assigns the store and registry callbacks. Give a fresh model its own registry and store.
- Keep reloads after distinct edits. A selection change could hide a missed callback by refreshing the model.

/tier /Volumes/970/dev/better-options/docs/plans/check-hosted-settings-model.md
