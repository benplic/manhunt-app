import XCTest
@testable import Manhunt

final class DisplayNameRulesTests: XCTestCase {
    func testBlockedNameRejected() {
        XCTAssertFalse(DisplayNameRules.isAllowed("hello retard"))
    }

    func testCleanNameAllowed() {
        XCTAssertTrue(DisplayNameRules.isAllowed("Casey Lee"))
    }

    func testBlockedTokenIsWholeWord() {
        XCTAssertFalse(DisplayNameRules.isAllowed("retarded"))
        XCTAssertTrue(DisplayNameRules.isAllowed("retardation"))
    }

    func testLeetspeakRejected() {
        XCTAssertFalse(DisplayNameRules.isAllowed("r3tard"))
    }
}