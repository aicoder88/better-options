import Foundation

/// Keeps a side button's press and release together: either both reach the
/// apps, or neither does. And a press that reached the apps does only that:
/// the button's own action stays quiet for it.
///
/// Whether a press is taken for dictation is decided when it arrives, and the
/// answer can change before the release does (the mouse's own report lands a
/// moment later). Deciding the release afresh let a press through and kept its
/// release, so the Mac believed the button was still held. Every left click
/// after that counted as a second button joining in, and menus that open on a
/// fresh press stopped opening in Codex and opencode (2026-10-20).
///
/// Each button keeps its own pairing. One shared flag let a back button held
/// over a forward button eat the forward button's release, the same stuck
/// button by another road.
struct SideButtonPairing {
    /// How close together the mouse's own report and the Mac's click must land
    /// to count as the same press.
    static let window: TimeInterval = 0.08

    private(set) var swallowedButtons: Set<Int64> = []

    /// True when this press or release must be kept from the apps.
    /// `takePress` is only asked about presses.
    mutating func shouldSwallow(button: Int64, pressed: Bool, takePress: () -> Bool) -> Bool {
        guard pressed else {
            return swallowedButtons.remove(button) != nil
        }
        // Every press starts its button's pairing again, so a release that
        // never arrived (mouse unplugged mid-hold, or sent while macOS had
        // switched the tap off) cannot eat the next one.
        if takePress() {
            swallowedButtons.insert(button)
            return true
        }
        swallowedButtons.remove(button)
        return false
    }
}

struct MediaKeyPairing {
    private var captured = Set<UInt32>()

    mutating func swallow(_ usage: UInt32, flags: Int, take: () -> Bool) -> Bool {
        switch (flags >> 8) & 0xff {
        case 0x0b: return captured.remove(usage) != nil
        case 0x0a:
            if flags & 1 != 0 { return captured.contains(usage) }
            if take() { captured.insert(usage); return true }
            captured.remove(usage)
            return false
        default: return false
        }
    }
}

/// HID reports can arrive in a burst before Quartz delivers the scrolls.
/// Store the original direction because macOS may reverse the Quartz sign.
struct WheelReports {
    private var reports: [(time: UInt64, delta: Int)] = []

    mutating func add(_ delta: Int, at time: UInt64) {
        if reports.count == 64 { reports.removeFirst() }
        reports.append((time, delta))
    }

    mutating func consume(at time: UInt64) -> Int? {
        reports.removeAll { time &- $0.time > 200_000_000 }
        return reports.isEmpty ? nil : reports.removeFirst().delta
    }
}
