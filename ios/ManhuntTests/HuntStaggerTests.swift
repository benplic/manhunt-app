import XCTest
@testable import Manhunt

final class HuntStaggerTests: XCTestCase {
    func testStaggerDelayCapsAndNonZero() {
        XCTAssertEqual(HuntStagger.delay(for: 0), 0, accuracy: 0.0001)
        XCTAssertGreaterThan(HuntStagger.delay(for: 1), 0)
        XCTAssertEqual(HuntStagger.delay(for: 99), HuntStagger.delay(for: 8), accuracy: 0.0001)
    }
}