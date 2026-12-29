import XCTest
@testable import Manhunt

@MainActor
final class PresetPackFilterTests: XCTestCase {
    func testIncognitoCreateDropsClassicShrinkKeys() {
        let mixed: [String: [String: RuleValue]] = [
            "power_ups": [
                "shrink_now_cost": .int(25),
                "listen_enabled": .bool(true),
                "scope_radius_m": .int(8),
            ],
        ]
        let filtered = PresetPackFilter.filter(mixed, presetID: "incognito")
        XCTAssertNil(filtered["power_ups"]?["shrink_now_cost"])
        XCTAssertEqual(filtered["power_ups"]?["listen_enabled"], .bool(true))
        XCTAssertEqual(filtered["power_ups"]?["scope_radius_m"], .int(8))
    }

    func testClassicCreateDropsIncognitoListenKeys() {
        let mixed: [String: [String: RuleValue]] = [
            "power_ups": [
                "listen_enabled": .bool(true),
                "shrink_now_cost": .int(25),
            ],
        ]
        let filtered = PresetPackFilter.filter(mixed, presetID: "classic")
        XCTAssertNil(filtered["power_ups"]?["listen_enabled"])
        XCTAssertEqual(filtered["power_ups"]?["shrink_now_cost"], .int(25))
    }

    func testIncognitoCreateOverridesKeepUWBPulseMethod() {
        let overrides = AppStore.createOverrides(
            modules: ModuleForm.offlineModules(),
            arena: Arena.sampleSquare(),
            presetID: "incognito"
        )
        XCTAssertEqual(overrides["tag_policy"]?["method"], .string("uwb_pulse"))
        XCTAssertNil(overrides["power_ups"]?["shrink_now_cost"])
    }

    func testClassicCreateOverridesDoNotShipUWBPulse() {
        let overrides = AppStore.createOverrides(
            modules: ModuleForm.offlineModules(),
            arena: Arena.sampleSquare(),
            presetID: "classic"
        )
        XCTAssertNotEqual(overrides["tag_policy"]?["method"], .string("uwb_pulse"))
    }
}