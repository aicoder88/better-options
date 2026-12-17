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

    var onPresenceUpdate: Callback?

    private var current: HandyProcess?
    var isRunning: Bool { current != nil }
    private(set) var isHolding = false
    private var workspaceObservers: [NSObjectProtocol] = []
    private var freezeWatch = HandyFreezeWatch()
    private var freezeTimer: Timer?
    private(set) var isRestarting = false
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
        isRunning && !isRestarting
    }

    /// On 2026-12-17 the helper starting and stopping made this app think Handy
    /// quit, so the thumb button went back to opening the app switcher.
    /// The worker has the same bundle ID and executable as Handy. Keep the
    /// verified main process even when Workspace lists only the worker.
    private struct HandyProcess {
        let pid: pid_t
        let bundleURL: URL?
        private let started: (UInt64, UInt64)

        init?(_ app: NSRunningApplication) {
            let pid = app.processIdentifier
            guard app.bundleIdentifier == HandyIntegration.bundleIdentifier,
                  !app.isTerminated, app.isFinishedLaunching,
                  let info = Self.liveInfo(pid),
                  let path = Self.executable(pid), path == app.executableURL?.path,
                  Self.executable(pid_t(info.pbi_ppid)) != path else {
                return nil
            }
            self.pid = pid
            bundleURL = app.bundleURL
            started = (info.pbi_start_tvsec, info.pbi_start_tvusec)
        }

        private static func executable(_ pid: pid_t) -> String? {
            var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
            let count = proc_pidpath(pid, &path, UInt32(path.count))
            guard count > 0 else { return nil }
            return String(decoding: path.prefix(Int(count)), as: UTF8.self)
        }

        private static func liveInfo(_ pid: pid_t) -> proc_bsdinfo? {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  info.pbi_status != UInt32(SZOMB), info.pbi_flags & UInt32(PROC_FLAG_INEXIT) == 0 else {
                return nil
            }
            return info
        }

        var isAlive: Bool {
            guard let info = Self.liveInfo(pid) else { return false }
            return started == (info.pbi_start_tvsec, info.pbi_start_tvusec)
        }

        func send(_ signal: Int32) -> Bool {
            isAlive && kill(pid, signal) == 0
        }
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
        // A release belongs only to the process that received the press.
        if current?.send(SIGUSR2) != true {
            updatePresence()
        }
    }

    private func startHold() {
        guard !isHolding, !isRestarting else { return }
        if current?.isAlive != true {
            updatePresence()
        }
        isHolding = current?.send(SIGUSR2) == true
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
              let app = current,
              let usage = Self.processorUsage(of: app.pid) else {
            return
        }

        guard freezeWatch.observe(pid: app.pid, usage: usage) else {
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

    private func restart(_ app: HandyProcess) {
        let pid = app.pid
        guard let url = app.bundleURL else {
            Self.log.error("Handy froze but its location is unknown; not restarting")
            return
        }

        guard app.send(SIGTERM) else {
            updatePresence()
            return
        }
        Self.log.error("Handy pid \(pid, privacy: .public) has frozen; restarting it")
        isRestarting = true
        lastRestart = Date()
        // Whatever was being held is lost: the release must not start a new recording.
        isHolding = false
        current = nil
        onPresenceUpdate?()

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondsToQuit) { [weak self] in
            // The PID may have been recycled during the grace period.
            _ = app.send(SIGKILL)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondsBeforeRelaunch) { [weak self] in
                MainActor.assumeIsolated {
                    self?.relaunch(url)
                }
            }
        }
    }

    private func relaunch(_ url: URL) {
        // A user or the system may already have reopened Handy.
        if let app = Self.findHandy() {
            isRestarting = false
            updatePresence(launched: app)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        Task { @MainActor in
            var launched: NSRunningApplication?
            do {
                launched = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            } catch {
                Self.log.error("Handy could not be reopened: \(error.localizedDescription, privacy: .public)")
            }
            isRestarting = false
            updatePresence(launched: launched.flatMap(HandyProcess.init))
        }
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
                    let launched = name == NSWorkspace.didLaunchApplicationNotification ? app : nil
                    self?.updatePresence(launched: launched.flatMap(HandyProcess.init))
                }
            }
            workspaceObservers.append(token)
        }
    }

    private static func findHandy() -> HandyProcess? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .lazy.compactMap(HandyProcess.init).first
    }

    private func updatePresence(launched: HandyProcess? = nil) {
        guard !isRestarting else { return }
        let wasRunning = isRunning
        if current?.isAlive != true {
            // Even a direct replacement with no gap ends the old hold.
            isHolding = false
            freezeWatch.reset()
            current = launched ?? Self.findHandy()
        }
        if isRunning != wasRunning {
            Self.log.notice("Handy is \(self.isRunning ? "running" : "not running", privacy: .public)")
        }
        // Reconcile the button on every poll, even if presence did not change.
        onPresenceUpdate?()
    }
}
