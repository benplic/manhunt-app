import XCTest
@testable import Manhunt

@MainActor
final class IncognitoPackChromeTests: XCTestCase {
    func testCreateOverridesCarryHuntStructureAndMapMode() async {
        let fake = FakeGameService()
        let store = AppStore(service: fake)
        store.signInPreview()
        store.beginCreate(submode: .incognito)
        await store.loadCreatePresetModules()
        IncognitoPackChrome.setHuntStructure("ffa", modules: &store.modules)
        IncognitoPackChrome.setMapMode("quiet", modules: &store.modules)
        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "incognito")
        XCTAssertEqual(fake.lastCreateOverrides?["roles"]?["hunt_structure"], .string("ffa"))
        XCTAssertEqual(fake.lastCreateOverrides?["map_mode"]?["mode"], .string("quiet"))
    }

    func testLobbyDraftSendsStructureAndMapMode() {
        let base = LobbyRuleDraft.incognitoLobby(timers: nil, hostOverrides: [:])
        var draft = base
        draft.huntStructure = "assigned_targets"
        draft.mapMode = "full"
        XCTAssertEqual(
            draft.overrides(against: base),
            [
                "roles": ["hunt_structure": .string("assigned_targets")],
                "map_mode": ["mode": .string("full")],
            ]
        )
    }

    func testIncognitoKitCatalogCoversDockIDs() {
        let ids = Set(SamplePark.incognitoKit.map(\.id))
        XCTAssertEqual(ids, ["scope", "shield", "listen", "tripwire", "footprints", "walkie"])
    }
}