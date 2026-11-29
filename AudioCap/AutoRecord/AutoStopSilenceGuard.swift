import Foundation

/// Tracks consecutive inactivity (RMS at or below a threshold) and signals when a recording session
/// should stop completely.
struct AutoStopSilenceGuard: Equatable, Sendable {
    var enabled: Bool
    var maxSilenceSeconds: Double
    var thresholdDb: Double

    private(set) var silenceStartedAt: Date?

    init(enabled: Bool = false, maxSilenceSeconds: Double = 10, thresholdDb: Double = -60) {
        self.enabled = enabled
        self.maxSilenceSeconds = maxSilenceSeconds
        self.thresholdDb = thresholdDb
    }

    mutating func reset() {
        silenceStartedAt = nil
    }

    /// Updates the guard with the latest measured RMS level at `now`.
    /// Returns `true` when `enabled` is true and consecutive silence has reached `maxSilenceSeconds`.
    mutating func update(rmsDb: Double, now: Date = Date()) -> Bool {
        guard enabled else {
            silenceStartedAt = nil
            return false
        }
        if rmsDb > thresholdDb {
            silenceStartedAt = nil
            return false
        }
        guard let started = silenceStartedAt else {
            silenceStartedAt = now
            return false
        }
        return now.timeIntervalSince(started) >= maxSilenceSeconds
    }
}
