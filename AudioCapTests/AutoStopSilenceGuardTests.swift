import XCTest
@testable import AudioCap

final class AutoStopSilenceGuardTests: XCTestCase {
    func testDisabledNeverTriggers() {
        var guardState = AutoStopSilenceGuard(enabled: false, maxSilenceSeconds: 10, thresholdDb: -60)
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(guardState.update(rmsDb: -90, now: start))
        XCTAssertFalse(guardState.update(rmsDb: -90, now: start.addingTimeInterval(30)))
    }

    func testTriggersAfterMaxSilenceSeconds() {
        var guardState = AutoStopSilenceGuard(enabled: true, maxSilenceSeconds: 10, thresholdDb: -60)
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(guardState.update(rmsDb: -60, now: start))
        XCTAssertFalse(guardState.update(rmsDb: -70, now: start.addingTimeInterval(9.9)))
        XCTAssertTrue(guardState.update(rmsDb: -70, now: start.addingTimeInterval(10.0)))
    }

    func testSoundResetsSilenceTimer() {
        var guardState = AutoStopSilenceGuard(enabled: true, maxSilenceSeconds: 10, thresholdDb: -60)
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(guardState.update(rmsDb: -75, now: start))
        XCTAssertFalse(guardState.update(rmsDb: -75, now: start.addingTimeInterval(8)))
        // Sound above threshold clears the silence timer.
        XCTAssertFalse(guardState.update(rmsDb: -40, now: start.addingTimeInterval(9)))
        XCTAssertNil(guardState.silenceStartedAt)
        // New silence starts counting from t = 10, so t = 18 is only 8 s.
        XCTAssertFalse(guardState.update(rmsDb: -75, now: start.addingTimeInterval(10)))
        XCTAssertFalse(guardState.update(rmsDb: -75, now: start.addingTimeInterval(18)))
        XCTAssertTrue(guardState.update(rmsDb: -75, now: start.addingTimeInterval(20)))
    }
}
