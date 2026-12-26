import Foundation

let back: Int64 = 3
let forward: Int64 = 4
var pairing = SideButtonPairing()

// The fault seen on 2026-10-20: the press went through, then the mouse's own
// report arrived and the release would have been kept. The release must go
// through, or the Mac thinks the button is still held.
precondition(!pairing.shouldSwallow(button: back, pressed: true) { false })
precondition(!pairing.shouldSwallow(button: back, pressed: false) { fatalError("releases are never asked") },
             "A release whose press went through must go through too")

// A kept press keeps its release.
precondition(pairing.shouldSwallow(button: back, pressed: true) { true })
precondition(pairing.shouldSwallow(button: back, pressed: false) { false })

// A release that never arrived cannot eat the next press's release.
precondition(pairing.shouldSwallow(button: back, pressed: true) { true })
precondition(!pairing.shouldSwallow(button: back, pressed: true) { false })
precondition(!pairing.shouldSwallow(button: back, pressed: false) { true })

// Forward held, back pressed and kept, forward let go first: forward's
// release must still reach the apps, and back's must still be kept.
precondition(!pairing.shouldSwallow(button: forward, pressed: true) { false })
precondition(pairing.shouldSwallow(button: back, pressed: true) { true })
precondition(!pairing.shouldSwallow(button: forward, pressed: false) { true },
             "Another button's kept press must not eat this button's release")
precondition(pairing.shouldSwallow(button: back, pressed: false) { false })

// Back kept, forward pressed through, back let go: back's release stays kept.
precondition(pairing.shouldSwallow(button: back, pressed: true) { true })
precondition(!pairing.shouldSwallow(button: forward, pressed: true) { false })
precondition(pairing.shouldSwallow(button: back, pressed: false) { false },
             "Another button's press must not free this button's kept release")
precondition(!pairing.shouldSwallow(button: forward, pressed: false) { true })

// A late physical report cannot revise a press already passed to the app.
precondition(!pairing.shouldSwallow(button: back, pressed: true) { false })
precondition(!pairing.shouldSwallow(button: back, pressed: false) { fatalError() })
precondition(pairing.shouldSwallow(button: back, pressed: true) { true })
precondition(pairing.swallowedButtons == [back])
precondition(pairing.shouldSwallow(button: back, pressed: false) { fatalError() })
precondition(pairing.swallowedButtons.isEmpty)

var media = MediaKeyPairing()
for mapped in [true, false] {
    precondition(media.swallow(233, flags: 0x0a00) { mapped } == mapped)
    precondition(media.swallow(233, flags: 0x0a01) { !mapped } == mapped)
    precondition(media.swallow(233, flags: 0x0b00) { !mapped } == mapped)
}
var reports = WheelReports()
reports.add(-1, at: 1)
reports.add(1, at: 2)
precondition(reports.consume(at: 3) == -1)
precondition(reports.consume(at: 4) == 1)
precondition(reports.consume(at: 5) == nil)
reports.add(-1, at: 6)
precondition(reports.consume(at: 300_000_000) == nil)
print("Button interruption, late input, media pairing and wheel reversals passed")
