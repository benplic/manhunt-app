import XCTest
@testable import Manhunt

final class StoreAgeRangeTests: XCTestCase {
    func testNilLowerBoundIsUnder13() {
        XCTAssertEqual(StoreAgeRange.decision(lowerBound: nil), .under13)
    }

    func testTwelveIsUnder13() {
        XCTAssertEqual(StoreAgeRange.decision(lowerBound: 12), .under13)
    }

    func testThirteenIsAllowed() {
        XCTAssertEqual(StoreAgeRange.decision(lowerBound: 13), .allow)
    }
}