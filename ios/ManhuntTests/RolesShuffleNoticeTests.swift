import XCTest
@testable import Manhunt

/// Lobby "roles shuffled" announcement and the role-label gate for FFA / ring.
final class RolesShuffleNoticeTests: XCTestCase {
    private func lobby(seq: Int?, role: PlayerRole = .seeker, structure: String? = nil) -> PlayerViewDTO {
        var view = Fixtures.liveView(phase: .lobby, role: role)
        view.rolesShuffleSeq = seq
        view.huntStructure = structure
        return view
    }

    func testAdvancingSequenceInTheLobbyAnnouncesTheNewRole() {
        let notice = RolesShuffleNotice.make(previous: lobby(seq: 1), next: lobby(seq: 2, role: .hider))
        XCTAssertEqual(notice?.seq, 2)
        XCTAssertEqual(notice?.title, "Roles shuffled")
        XCTAssertEqual(notice?.detail, "You are a hider.")
    }

    func testSameSequenceDoesNotReplayTheBanner() {
        XCTAssertNil(RolesShuffleNotice.make(previous: lobby(seq: 2), next: lobby(seq: 2)))
    }

    func testFirstSnapshotNeverAnnounces() {
        XCTAssertNil(RolesShuffleNotice.make(previous: nil, next: lobby(seq: 3)))
    }

    func testOlderServerWithoutSequenceNeverAnnounces() {
        XCTAssertNil(RolesShuffleNotice.make(previous: lobby(seq: nil), next: lobby(seq: nil)))
    }

    func testNoAnnouncementOutsideTheLobby() {
        var live = lobby(seq: 2)
        live.phase = .active
        XCTAssertNil(RolesShuffleNotice.make(previous: lobby(seq: 1), next: live))
    }

    func testFreeForAllAnnouncesWithoutNamingARole() {
        let notice = RolesShuffleNotice.make(
            previous: lobby(seq: 1, structure: "ffa"),
            next: lobby(seq: 2, role: .hider, structure: "ffa")
        )
        XCTAssertEqual(notice?.detail, "Everyone was reassigned.")
    }

    func testRoleLabelsShowOnlyForTeams() {
        XCTAssertTrue(RoleChrome.showsRoleLabels(huntStructure: nil))
        XCTAssertTrue(RoleChrome.showsRoleLabels(huntStructure: "teams"))
        XCTAssertFalse(RoleChrome.showsRoleLabels(huntStructure: "ffa"))
        XCTAssertFalse(RoleChrome.showsRoleLabels(huntStructure: "assigned_targets"))
    }

    @MainActor
    func testApplyShowsBannerForEveryShuffleAndClearsOnStart() {
        let store = AppStore.makePreview()
        store.signInPreview()
        store.apply(lobby(seq: 1))
        XCTAssertNil(store.rolesShuffleNotice)

        store.apply(lobby(seq: 2, role: .hider))
        XCTAssertEqual(store.rolesShuffleNotice?.detail, "You are a hider.")

        var live = lobby(seq: 2, role: .hider)
        live.phase = .active
        store.apply(live)
        XCTAssertNil(store.rolesShuffleNotice)
    }
}
