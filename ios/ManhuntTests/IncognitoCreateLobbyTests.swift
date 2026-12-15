import XCTest
@testable import Manhunt

@MainActor
final class IncognitoCreateLobbyTests: XCTestCase {
    func testIncognitoRulesEditorHidesClassicPowerUps() {
        XCTAssertFalse(
            IncognitoRulesEditor.showsPowerUpRow("radar_enabled", incognitoPackRulesOnly: true)
        )
        XCTAssertTrue(
            IncognitoRulesEditor.showsPowerUpRow("scope_enabled", incognitoPackRulesOnly: true)
        )
        XCTAssertTrue(
            IncognitoRulesEditor.showsPowerUpRow("shield_pulse_block", incognitoPackRulesOnly: true)
        )
    }

    func testIncognitoPackRulesEditorOnlyWhenEditingCreateRules() {
        let store = AppStore.makePreview()
        store.signInPreview()
        store.createPresetID = "incognito"
        store.presetManagementEnabled = false
        XCTAssertTrue(store.incognitoPackRulesEditorOnly)
        store.presetManagementEnabled = true
        XCTAssertFalse(store.incognitoPackRulesEditorOnly)
    }

    @MainActor
    func testHuntStructureSurvivesAfterModuleLoad() async {
        let fake = FakeGameService()
        let store = AppStore(service: fake)
        store.signInPreview()
        store.beginCreate(submode: .incognito)
        let deadline = Date().addingTimeInterval(2)
        while store.screen != .createGame, Date() < deadline {
            await Task.yield()
        }
        XCTAssertEqual(store.screen, .createGame)
        IncognitoPackChrome.setHuntStructure("ffa", modules: &store.modules)
        IncognitoPackChrome.setMapMode("quiet", modules: &store.modules)
        XCTAssertEqual(IncognitoPackChrome.huntStructure(in: store.modules), "ffa")
        XCTAssertEqual(IncognitoPackChrome.mapMode(in: store.modules), "quiet")
    }

    @MainActor
    func testCreateOverridesCarryStructureAfterPickerEdit() async {
        let fake = FakeGameService()
        let store = AppStore(service: fake)
        store.signInPreview()
        store.beginCreate(submode: .incognito)
        let deadline = Date().addingTimeInterval(2)
        while store.screen != .createGame, Date() < deadline {
            await Task.yield()
        }
        IncognitoPackChrome.setHuntStructure("assigned_targets", modules: &store.modules)
        IncognitoPackChrome.setMapMode("full", modules: &store.modules)
        store.openLobbyAsHost()
        XCTAssertEqual(fake.lastCreateOverrides?["roles"]?["hunt_structure"], .string("assigned_targets"))
        XCTAssertEqual(fake.lastCreateOverrides?["map_mode"]?["mode"], .string("full"))
    }
}