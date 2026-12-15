import XCTest
@testable import Manhunt

/// AppStore peak firing via `PeakTrigger` on lobby→live and live→results.
final class PeakStoreTests: XCTestCase {
    @MainActor
    private func storeWithSafetyAcked() -> (AppStore, UserDefaults, String) {
        let suite = "manhunt.tests.peaks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: AppStore.safetyAcknowledgedKey)
        let store = AppStore(service: FakeGameService(), defaults: defaults)
        store.signInPreview()
        return (store, defaults, suite)
    }

    @MainActor
    func testLobbyEnterLiveFiresStartPeak() {
        let (store, defaults, suite) = storeWithSafetyAcked()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "classic")
        XCTAssertEqual(store.screen, .lobby)
        store.randomizeRoles(seekerCount: 1)
        XCTAssertNil(store.startMatch())
        XCTAssertEqual(store.screen, .live)
        XCTAssertEqual(store.peakAnnouncement?.kind, .start)
        XCTAssertEqual(store.peakAnnouncement?.title, PeakCopy.startTitle(presetId: "classic"))
    }

    @MainActor
    func testClearPeakAnnouncementClearsState() {
        let (store, defaults, suite) = storeWithSafetyAcked()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "classic")
        store.randomizeRoles(seekerCount: 1)
        _ = store.startMatch()
        XCTAssertNotNil(store.peakAnnouncement)
        store.clearPeakAnnouncement()
        XCTAssertNil(store.peakAnnouncement)
    }

    @MainActor
    func testLiveToResultsFiresEndPeak() {
        let (store, defaults, suite) = storeWithSafetyAcked()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "classic")
        store.randomizeRoles(seekerCount: 1)
        _ = store.startMatch()
        store.clearPeakAnnouncement()
        store.endMatch()
        XCTAssertEqual(store.screen, .results)
        XCTAssertEqual(store.peakAnnouncement?.kind, .end)
        XCTAssertEqual(store.peakAnnouncement?.title, PeakCopy.endTitle(winner: "seekers"))
    }

}