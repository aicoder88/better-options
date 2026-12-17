import AppKit
import Darwin
import os

/// Hold-to-talk dictation through Handy.
///
/// Handy starts or stops a plain transcription every time it receives SIGUSR2
/// (the same thing `handy --toggle-transcription` sends). No keys are faked and
/// nothing has to match Handy's own shortcut: the button going down sends one
/// signal, the button coming up sends the next.
@MainActor
final class HandyIntegration {
    typealias Callback = () -> Void

    nonisolated static let bundleIdentifier = "com.pais.handy"

    var onStateChange: Callback?

    private(set) var isRunning = false
    private(set) var isHolding = false
    private var workspaceObservers: [NSObjectProtocol] = []
    private var freezeWatch = HandyFreezeWatch()
    private var freezeTimer: Timer?
    private var isRestarting = false
    private var lastRestart: Date?

    private static let log = Logger(subsystem: "com.purr.betteroptions", category: "handy")
    /// During a long memory shortage macOS can pause a restarted Handy again; do
    /// not make things worse by restarting it over and over.
    private static let minimumSecondsBetweenRestarts: TimeInterval = 120
    /// How long Handy gets to quit by itself. A stopped program never will.
    private static let secondsToQuit: TimeInterval = 2
    private static let secondsBeforeRelaunch: TimeInterval = 1

    /// Handy is open, so a press will be heard.
    var isReady: Bool {
        isRunning
    }

    /// The last Handy seen in the app list, kept to vouch for it while that
    /// list briefly forgets it.
    private var lastSeenPID: pid_t?

    /// Handy's own process, if it is alive.
    ///
    /// Handy starts and stops a helper copy of itself for every transcription.
    /// macOS announces each one as Handy launching or quitting, and while that
    /// happens its app list can briefly hold no live Handy at all. On
    /// 2026-12-17 a burst of seven such moments ended on "not running", so the
    /// thumb button was handed back to the mouse, which then opened the app
    /// switcher instead of dictating. So a Handy that was seen before counts
    /// as running for as long as its process is still alive.
    private var runningPID: pid_t? {
        if let pid = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier)
            .first(where: { !$0.isTerminated })?
            .processIdentifier {
            lastSeenPID = pid
            return pid
        }
        if let pid = lastSeenPID, Self.isAlive(pid) {
            return pid
        }
        lastSeenPID = nil
        return nil
    }

    /// True while the process exists and is not a finished, unreaped one.
    nonisolated static func isAlive(_ pid: pid_t) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else {
            return false
        }
        return info.pbi_status != UInt32(SZOMB)
    }

    func refreshConfiguration() {
        observeWorkspaceIfNeeded()
        updatePresence()
        watchForFreezeIfNeeded()
    }

    func dispatchPTTEvent(pressed: Bool) {
        if pressed {
            startHold()
        } else {
            releaseHold()
        }
    }

    /// For a control with no separate release, such as a wheel tick.
    func togglePTT() {
        if isHolding {
            releaseHold()
        } else {
            startHold()
        }
    }

    func releaseHold() {
        guard isHolding else {
            return
        }
        isHolding = false
        signalHandy()
    }

    private func startHold() {
        guard !isHolding else {
            return
        }
        isHolding = signalHandy()
    }

    /// Sends Handy its start/stop signal. False when Handy is not there to hear it.
    @discardableResult
    private func signalHandy() -> Bool {
        guard let pid = runningPID else {
            updatePresence()
            return false
        }
        return kill(pid, SIGUSR2) == 0
    }

    private func watchForFreezeIfNeeded() {
        guard freezeTimer == nil else {
            return
        }

        freezeTimer = Timer.scheduledTimer(withTimeInterval: HandyFreezeWatch.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // Also the safety net for a missed launch or quit notice: a
                // wrong "not running" mends itself within one tick.
                self?.updatePresence()
                self?.checkForFreeze()
            }
        }
    }

    private func checkForFreeze() {
        guard !isRestarting,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier)
                .first(where: { !$0.isTerminated }),
              let usage = Self.processorUsage(of: app.processIdentifier) else {
            return
        }

        guard freezeWatch.observe(pid: app.processIdentifier, usage: usage) else {
            return
        }

        if let lastRestart, Date().timeIntervalSince(lastRestart) < Self.minimumSecondsBetweenRestarts {
            return
        }
        restart(app)
    }

    /// Nil when the reading failed, which says nothing about Handy.
    private static func processorUsage(of pid: pid_t) -> UInt64? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else {
            return nil
        }
        return info.pti_total_user + info.pti_total_system
    }

    private func restart(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard let url = app.bundleURL else {
            Self.log.error("Handy froze but its location is unknown; not restarting")
            return
        }

        Self.log.error("Handy pid \(pid, privacy: .public) has frozen; restarting it")
        isRestarting = true
        lastRestart = Date()
        // Whatever was being held is lost: the release must not start a new recording.
        isHolding = false
        kill(pid, SIGTERM)

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondsToQuit) { [weak self] in
            kill(pid, SIGKILL)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondsBeforeRelaunch) { [weak self] in
                MainActor.assumeIsolated {
                    self?.relaunch(url)
                }
            }
        }
    }

    private func relaunch(_ url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error {
                Self.log.error("Handy could not be reopened: \(error.localizedDescription, privacy: .public)")
            }
        }
        isRestarting = false
        freezeWatch.reset()
    }

    private func observeWorkspaceIfNeeded() {
        guard workspaceObservers.isEmpty else {
            return
        }

        let center = NSWorkspace.shared.notificationCenter
        // Nothing runs while the Mac sleeps, so that silence proves nothing.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.freezeWatch.reset()
                }
            }
            workspaceObservers.append(token)
        }

        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.bundleIdentifier else {
                    return
                }
                MainActor.assumeIsolated {
                    self?.updatePresence()
                }
            }
            workspaceObservers.append(token)
        }
    }

    private func updatePresence() {
        let running = runningPID != nil
        if !running {
            // Handy quit mid-hold: there is nothing left to stop.
            isHolding = false
        }
        guard running != isRunning else {
            return
        }
        isRunning = running
        Self.log.notice("Handy is \(running ? "running" : "not running", privacy: .public)")
        onStateChange?()
    }
}
