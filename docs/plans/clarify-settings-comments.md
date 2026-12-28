# Clarify Better Options settings comments

Keep the startup order, device constraints, saved bindings and rollback behavior described in the existing plans. Change comments only.

1. DONE Clarify the menu and settings comments (B25), callback order and rollback (BETTER-NEW-1 and BETTER-NEW-2), the fallback snapshot (BETTER-NEW-3), startup state (BETTER-NEW-4) and immediate saves and control values (BETTER-NEW-5). [astra/high]
   -> verify: Compare the three files byte for byte with revision 26e3e2adc3489dfc85bf9dcd14a9acaeb30738b9 outside the named comment lines. Check directives, multiline strings and whitespace. Review the callback order and the device and profile reset paths in source without running the app.
   Passed: On 2026-12-28 the only changed lines were comments. Every other byte matched, including the six lines of the alert string. The whitespace check passed.
   Evidence: The original lines were AppCoordinator 99, 420, 454–458, 523–524 and 733–734, SettingsStore 417–418 and 428, and SettingsView 4–5, 20–25, 36, 74, 107, 117, 146, 175–176 and 246–247. The replacement comments are AppCoordinator 99 and 453–454, SettingsStore 417–418 and 428, and SettingsView 18–20, 68, 101, 111, 140 and 169.
   Evidence: The store calls onChange after a save or rollback and then calls onBindingsChanged. A profile reset clears the selected device’s overrides for that app.
   Evidence: Independent review confirmed B25 and BETTER-NEW-1. For BETTER-NEW-2, SettingsStore lines 444–445, 451–492 and 599–612 show that a failed read leaves the snapshot intact. A rejected edit restores that snapshot before the coordinator refreshes the menu. It can differ from the current file.
   Evidence: For BETTER-NEW-3 through BETTER-NEW-5, the store initializes its rollback snapshot with defaults. Startup reads the current store value before input starts. Binding and wheel edits attempt to save immediately. After a rollback the view reloads current store values. Reversing these ten comment lines reproduced the three previous file hashes.
   Revision: 26e3e2adc3489dfc85bf9dcd14a9acaeb30738b9 with the three Swift files below. The full-index binary diff has SHA-256 23734e9f50f6d3a589cf4ed5158cb627cefa685da66e516ff022d6feb9fa5bfb.
   Evidence: On 2026-12-28 all four static review passes succeeded for the source diff above. Independent review confirmed the comments describe the implemented behavior and every byte outside the agreed comments stayed unchanged.
   Writes: Sources/AppCoordinator.swift
   Writes: Sources/SettingsStore.swift
   Writes: Sources/SettingsView.swift
   Writes: docs/plans/clarify-settings-comments.md

## Traps

- Keep the explanations for the combined icon, delayed startup, immediate persistence and disconnected devices.
- A rejected save restores the in-memory snapshot, which starts with defaults and changes after a successful load or save.

/tier /Volumes/970/dev/better-options/docs/plans/clarify-settings-comments.md
