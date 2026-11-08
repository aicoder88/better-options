import AppKit
import Carbon
import os

/// Watches for another app locking the keyboard (macOS "secure input").
///
/// While a password box holds that lock, macOS refuses to let this app talk to
/// the mouse, so the thumb button cannot start dictation. Nothing can get
/// around the lock; it is a password safeguard. What this does instead:
/// says so on screen once the lock has lasted long enough to be a problem
/// rather than a password being typed, and takes the thumb button back the
/// moment the lock ends instead of at the next half-minute retry.
///
/// On 2026-11-08 Chrome held the lock for eleven minutes and the thumb button
/// was silently dead the whole time.
@MainActor
final class KeyboardLockWatch {
    /// Called with the locking app's name when a warning is due, and with nil
    /// when the lock ends.
    var onChange: ((_ lockingApp: String?) -> Void)?

    private static let log = Logger(subsystem: "com.purr.betteroptions", category: "lock")
    private static let pollInterval: TimeInterval = 2
    /// Typing a password takes a few seconds; a lock older than this is a box
    /// left selected.
    static let warnAfter: TimeInterval = 20

    private var timer: Timer?
    private var lockedSince: Date?
    private var hasWarned = false

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poll()
            }
        }
    }

    private func poll() {
        guard IsSecureEventInputEnabled() else {
            if lockedSince != nil {
                Self.log.notice("keyboard lock ended")
                lockedSince = nil
                hasWarned = false
                onChange?(nil)
            }
            return
        }

        let now = Date()
        let since = lockedSince ?? now
        lockedSince = since
        guard !hasWarned, now.timeIntervalSince(since) >= Self.warnAfter else {
            return
        }
        hasWarned = true
        let name = Self.lockingAppName() ?? "Another app"
        Self.log.notice("keyboard locked by \(name, privacy: .public); warning")
        onChange?(name)
    }

    /// The app holding the lock, from the window server's session record.
    private static func lockingAppName() -> String? {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              let pid = session["kCGSSessionSecureInputPID"] as? Int32 ?? (session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value,
              let app = NSRunningApplication(processIdentifier: pid_t(pid)) else {
            return nil
        }
        return app.localizedName
    }
}
