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

    /// Classic and Incognito both ship a `shield` chip. Merging catalogs must not
    /// trap on Dictionary(uniqueKeysWithValues:), and Incognito dock chrome wins.
    func testDockPowerChipsMergesSharedShieldWithoutCrashing() {
        let fake = FakeGameService()
        let store = AppStore(service: fake)
        store.signInPreview()
        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "incognito")
        store.randomizeRoles(seekerCount: 1)
        _ = store.startMatch()
        guard var snapshot = store.match?.snapshot else {
            return XCTFail("Expected a live match")
        }
        snapshot.you.role = .hider
        snapshot.phase = .active
        // Server list includes an Incognito-only id so the dock prefers that pack's chrome.
        snapshot.powerUps = [
            PowerUpDTO(id: "shield", title: "Shield", cost: 50, role: .hider, available: true),
            PowerUpDTO(id: "listen", title: "Listen", cost: 35, role: .hider, available: true),
        ]
        store.match?.snapshot = snapshot

        let chips = store.dockPowerChips()
        XCTAssertEqual(chips.map(\.id), ["shield", "listen"])
        XCTAssertEqual(chips.first { $0.id == "shield" }?.detail, "Block one incoming pulse")
        XCTAssertEqual(chips.first { $0.id == "shield" }?.systemImage, "shield.fill")
    }

    func testClassicDockKeepsTimedShieldDetailWhenServerListsPowerUps() {
        let fake = FakeGameService()
        let store = AppStore(service: fake)
        store.signInPreview()
        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "classic")
        store.randomizeRoles(seekerCount: 1)
        _ = store.startMatch()
        guard var snapshot = store.match?.snapshot else {
            return XCTFail("Expected a live match")
        }
        snapshot.you.role = .hider
        snapshot.phase = .active
        snapshot.powerUps = [
            PowerUpDTO(id: "shield", title: "Shield", cost: 70, role: .hider, available: true),
            PowerUpDTO(id: "radar", title: "Radar", cost: 40, role: .hider, available: true),
        ]
        store.match?.snapshot = snapshot

        let chips = store.dockPowerChips()
        XCTAssertEqual(chips.map(\.id), ["shield", "radar"])
        XCTAssertEqual(chips.first { $0.id == "shield" }?.detail, "Untaggable for 30s")
    }
}