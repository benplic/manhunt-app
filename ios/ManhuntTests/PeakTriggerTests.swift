import XCTest
@testable import Manhunt

final class PeakTriggerTests: XCTestCase {
    func testLobbyToLiveEmitsStart() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .lobby, phase: .lobby, role: .hider),
            to: .init(screen: .live, phase: .headStart, role: .hider)
        )
        XCTAssertEqual(peak, .start)
    }

    func testRoleAssignmentEmitsRoleReveal() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .lobby, phase: .lobby, role: .unassigned),
            to: .init(screen: .lobby, phase: .lobby, role: .seeker)
        )
        XCTAssertEqual(peak, .roleReveal)
    }

    func testLiveToResultsEmitsEnd() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .live, phase: .active, role: .hider),
            to: .init(screen: .results, phase: .ended, role: .hider)
        )
        XCTAssertEqual(peak, .end)
    }

    func testAlreadyLiveDoesNotRetriggerStart() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .live, phase: .headStart, role: .hider),
            to: .init(screen: .live, phase: .active, role: .hider)
        )
        XCTAssertNil(peak)
    }

    /// Role already assigned before enter live → start only (not roleReveal).
    func testUnassignedEnteringLiveWithRoleEmitsStartNotDouble() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .lobby, phase: .lobby, role: .hider),
            to: .init(screen: .live, phase: .headStart, role: .hider)
        )
        XCTAssertEqual(peak, .start)
    }

    /// Role assigned on the same snapshot as lobby→live — roleReveal wins over start.
    func testRoleAssignOnEnterLiveEmitsRoleRevealNotStart() {
        let peak = PeakTrigger.peak(
            from: .init(screen: .lobby, phase: .lobby, role: .unassigned),
            to: .init(screen: .live, phase: .headStart, role: .hider)
        )
        XCTAssertEqual(peak, .roleReveal)
    }
}