import XCTest
@testable import WatchingYou

final class IdleDetectorTests: XCTestCase {
    func test_isIdle_returnsTrue_whenSecondsExceedThreshold() {
        let detector = IdleDetector(provider: { 200 })

        XCTAssertTrue(detector.isIdle(threshold: 180))
    }

    func test_isIdle_returnsFalse_whenSecondsBelowThreshold() {
        let detector = IdleDetector(provider: { 5 })

        XCTAssertFalse(detector.isIdle(threshold: 180))
    }

    func test_isIdle_returnsFalse_whenExactlyAtThreshold() {
        let detector = IdleDetector(provider: { 180 })

        XCTAssertFalse(detector.isIdle(threshold: 180))
    }
}
