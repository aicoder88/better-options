/// Decides whether Handy has frozen, from how much processor time it has used.
///
/// A running Handy always uses a little, even when idle. On 2026-11-01 macOS paused
/// it during a memory shortage and never woke it: it stayed "open", used nothing,
/// and ignored every press until someone restarted it. Stopping it by hand reads
/// exactly zero, while an idle one never did across repeated readings.
struct HandyFreezeWatch {
    /// How long between readings, in seconds.
    static let checkInterval: Double = 15
    /// Readings in a row with no change before Handy counts as frozen.
    static let silentChecksBeforeFrozen = 3

    private var pid: Int32?
    private var lastUsage: UInt64 = 0
    private var silentChecks = 0

    /// One reading. True when Handy has now been silent long enough to be frozen.
    mutating func observe(pid: Int32, usage: UInt64) -> Bool {
        guard pid == self.pid else {
            self.pid = pid
            lastUsage = usage
            silentChecks = 0
            return false
        }

        silentChecks = usage == lastUsage ? silentChecks + 1 : 0
        lastUsage = usage
        return silentChecks >= Self.silentChecksBeforeFrozen
    }

    /// Forget everything, for example after the Mac slept and nothing could run.
    mutating func reset() {
        pid = nil
        lastUsage = 0
        silentChecks = 0
    }
}
