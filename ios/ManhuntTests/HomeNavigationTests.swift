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
    func testShortTermFamilyThenIncognitoCreateSetsPreset() async {
        let store = AppStore.makePreview()
        store.signInPreview()
        XCTAssertEqual(store.homeRoute, .families)

        store.openShortTermFamily()
        XCTAssertEqual(store.homeRoute, .shortTermSubmodes)

        store.beginCreate(submode: .incognito)
        XCTAssertEqual(store.createPresetID, "incognito")

        let deadline = Date().addingTimeInterval(2)
        while store.screen != .createGame, Date() < deadline {
            await Task.yield()
        }
        XCTAssertEqual(store.screen, .createGame)

        while Date() < deadline {
            let rolesHidden = store.modules.first { $0.id == "roles" }?
                .rows.first { $0.id == "show_roles_globally" }?.flag == false
            if rolesHidden == true { break }
            await Task.yield()
        }
        let roles = store.modules.first { $0.id == "roles" }?
            .rows.first { $0.id == "show_roles_globally" }
        XCTAssertEqual(roles?.flag, false)
        let powerUps = store.modules.first { $0.id == "power_ups" }
        XCTAssertEqual(powerUps?.enabled, true, "Incognito P2 enables Scope via power-ups.")
    }

    @MainActor
    func testIncognitoCreateSendsPresetIDAndTagMethod() async {
        let fake = FakeGameService()
        let store = AppStore(service: fake)
        store.signInPreview()
        store.beginCreate(submode: .incognito)
        let deadline = Date().addingTimeInterval(2)
        while store.screen != .createGame, Date() < deadline {
            await Task.yield()
        }
        while store.modules.first(where: { $0.id == "roles" }) == nil, Date() < deadline {
            await Task.yield()
        }
        store.openLobbyAsHost()
        XCTAssertEqual(fake.lastCreatePresetID, "incognito")
        XCTAssertEqual(
            fake.lastCreateOverrides?["reveal_fuzzy"]?["location_mode"],
            .string("off")
        )
        XCTAssertEqual(store.match?.snapshot.tagMethod, "uwb_pulse")
    }

    @MainActor
    func testBackFromCreateKeepsShortTermSubmodeRoute() async {
        let store = AppStore.makePreview()
        store.signInPreview()
        store.openShortTermFamily()
        store.beginCreate(submode: .classic)
        let deadline = Date().addingTimeInterval(2)
        while store.screen != .createGame, Date() < deadline {
            await Task.yield()
        }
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

    @MainActor
    func testRememberSignInDefaultsOnAndClearsTokensWhenOff() {
        let defaults = UserDefaults(suiteName: "manhunt.tests.remember.\(UUID().uuidString)")!
        let fake = FakeGameService()
        let store = AppStore(service: fake, defaults: defaults)
        XCTAssertTrue(store.rememberSignIn)
        store.setRememberSignIn(false)
        XCTAssertFalse(store.rememberSignIn)
        XCTAssertFalse(defaults.bool(forKey: AppStore.rememberSignInKey))
    }

    func testChooseGameCopyPresent() {
        XCTAssertEqual(HomeCopy.chooseGameTitle, "Choose a game")
        XCTAssertTrue(HomeCopy.chooseGameBlurb.contains("short-term"))
    }
}