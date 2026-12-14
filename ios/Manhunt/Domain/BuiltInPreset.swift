import Foundation

/// Built-in preset module defaults. Mirrors `server/app/presets/incognito.py` for offline tests.
enum BuiltInPreset {
    static func moduleOverrides(presetID: String) -> [String: [String: RuleValue]] {
        switch presetID {
        case "incognito": return incognitoModules
        default: return [:]
        }
    }

  private static let incognitoModules: [String: [String: RuleValue]] = [
        "tag_policy": [
            "method": .string("uwb_pulse"),
            "radius_m": .int(3),
            "pulse_cooldown_s": .int(20),
            "volume": .string("bubble"),
        ],
        "reveal_fuzzy": ["location_mode": .string("off")],
        "reveal_seekers": ["location_mode": .string("off")],
        "hot_cold": ["enabled": .bool(false)],
        "power_ups": ["enabled": .bool(false)],
        "roles": [
            "show_roles_globally": .bool(false),
            "hunt_structure": .string("teams"),
        ],
        "blind_lobby": ["enabled": .bool(false)],
    ]
}