import XCTest
@testable import Manhunt

final class HuntMatchedNavTests: XCTestCase {
    func testJoinCodeChromeUsesSharedMonospaceScale() {
        XCTAssertEqual(HuntJoinCodeChrome.fontSize, 28, accuracy: 0.001)
        XCTAssertGreaterThan(HuntJoinCodeChrome.tracking, 0)
    }

    func testResultsTitleTypographyMatchesEndPeak() {
        XCTAssertEqual(HuntMatchedNav.resultsTitlePointSize, 44, accuracy: 0.001)
        XCTAssertLessThan(HuntFont.titleTracking(for: HuntMatchedNav.resultsTitlePointSize), 0)
    }

    func testResultsWinnerStringsAlignWithPeakCopy() {
        XCTAssertEqual(PeakCopy.endTitle(winner: "hiders"), "HIDERS WIN")
        XCTAssertEqual(PeakCopy.endTitle(winner: "seekers"), "SEEKERS WIN")
        XCTAssertEqual(PeakCopy.endTitle(winner: "none"), "HUNT OVER")
    }
}