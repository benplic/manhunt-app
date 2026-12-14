import XCTest
@testable import Manhunt

/// Home family / submode copy and navigation (no simulator).
final class HomeNavigationTests: XCTestCase {
    func testHomeCopyIncludesShortAndLongTermTitles() {
        XCTAssertEqual(HomeCopy.shortTermTitle, "Short-term games")
        XCTAssertEqual(HomeCopy.longTermTitle, "Long-term games")
        XCTAssertTrue(HomeCopy.shortTermBlurb.contains("park or plaza"))
        XCTAssertTrue(HomeCopy.longTermBlurb.contains("Days-or-weeks"))
    }

    func testIncognitoBlurbMentionsCrowdedAreas() {
        XCTAssertTrue(HomeCopy.incognitoBlurb.lowercased().contains("crowded"))
    }

    @MainActor
    func testShortTermFamilyThenIncognitoCreateSetsPreset() {
        let store = AppStore.makePreview()
        store.signInPreview()
        XCTAssertEqual(store.homeRoute, .families)

        store.openShortTermFamily()
        XCTAssertEqual(store.homeRoute, .shortTermSubmodes)

        store.beginCreate(submode: .incognito)
        XCTAssertEqual(store.screen, .createGame)
        XCTAssertEqual(store.createPresetID, "incognito")
    }

    @MainActor
    func testBackFromCreateKeepsShortTermSubmodeRoute() {
        let store = AppStore.makePreview()
        store.signInPreview()
        store.openShortTermFamily()
        store.beginCreate(submode: .classic)
        store.backFromCreate()
        XCTAssertEqual(store.screen, .home)
        XCTAssertEqual(store.homeRoute, .shortTermSubmodes)
    }

    @MainActor
    func testSignOutResetsHomeRouteToFamilies() {
        let store = AppStore.makePreview()
        store.signInPreview()
        store.openLongTermFamily()
        store.signOut()
        XCTAssertEqual(store.screen, .signedOut)
        store.signInPreview()
        XCTAssertEqual(store.homeRoute, .families)
    }
}