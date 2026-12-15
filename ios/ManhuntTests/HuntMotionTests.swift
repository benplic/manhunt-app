import XCTest
@testable import Manhunt

final class HuntMotionTests: XCTestCase {
    func testEntranceScaleNeverZero() {
        XCTAssertGreaterThanOrEqual(HuntMotion.entranceScale(reduceMotion: false), 0.96)
        XCTAssertEqual(HuntMotion.entranceScale(reduceMotion: true), 1)
    }

    func testAllowsTravelRespectsReduceMotion() {
        XCTAssertTrue(HuntMotion.allowsTravel(reduceMotion: false))
        XCTAssertFalse(HuntMotion.allowsTravel(reduceMotion: true))
    }

    func testSpacingScale() {
        XCTAssertEqual(HuntSpacing.xxs, 4)
        XCTAssertEqual(HuntSpacing.xs, 8)
        XCTAssertEqual(HuntSpacing.sm, 12)
        XCTAssertEqual(HuntSpacing.md, 16)
        XCTAssertEqual(HuntSpacing.lg, 24)
    }

    func testLargeTitleTrackingIsNegative() {
        XCTAssertLessThan(HuntFont.titleTracking(for: 40), 0)
        XCTAssertEqual(HuntFont.titleTracking(for: 17), 0, accuracy: 0.001)
    }
}