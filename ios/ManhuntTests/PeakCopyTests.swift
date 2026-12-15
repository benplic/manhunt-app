import XCTest
@testable import Manhunt

final class PeakCopyTests: XCTestCase {
    func testStartTitles() {
        XCTAssertEqual(PeakCopy.startTitle(presetId: "classic"), "HUNT STARTED")
        XCTAssertEqual(PeakCopy.startTitle(presetId: "incognito"), "HUNT STARTED")
    }

    func testRoleTitlesAndHints() {
        XCTAssertEqual(PeakCopy.roleTitle(role: .hider), "HIDER")
        XCTAssertEqual(PeakCopy.roleTitle(role: .seeker), "SEEKER")
        XCTAssertFalse(PeakCopy.roleDutyHint(role: .hider).isEmpty)
        XCTAssertFalse(PeakCopy.roleDutyHint(role: .seeker).isEmpty)
    }

    func testEndTitles() {
        XCTAssertEqual(PeakCopy.endTitle(winner: "hiders"), "HIDERS WIN")
        XCTAssertEqual(PeakCopy.endTitle(winner: "seekers"), "SEEKERS WIN")
        XCTAssertEqual(PeakCopy.endTitle(winner: nil), "HUNT OVER")
    }
}