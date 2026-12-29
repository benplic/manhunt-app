import XCTest
@testable import Manhunt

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
}