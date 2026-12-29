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
            "friendly_fire": .bool(false),
        ],
        "map_mode": ["mode": .string("periodic")],
        "reveal_fuzzy": ["location_mode": .string("fuzzy")],
        "reveal_seekers": ["location_mode": .string("fuzzy")],
        "hot_cold": ["enabled": .bool(false)],
        "power_ups": [
            "enabled": .bool(true),
            "scope_enabled": .bool(true),
            "scope_cost": .int(50),
            "scope_radius_m": .int(8),
            "shield_enabled": .bool(true),
            "shield_cost": .int(50),
            "shield_pulse_block": .bool(true),
            "listen_enabled": .bool(true),
            "listen_cost": .int(35),
            "listen_duration": .int(10),
            "tripwire_enabled": .bool(true),
            "tripwire_cost": .int(40),
            "tripwire_duration": .int(90),
            "tripwire_max_active": .int(2),
            "tripwire_inner_m": .int(4),
            "tripwire_outer_m": .int(12),
            "footprints_enabled": .bool(true),
            "footprints_cost": .int(45),
            "footprints_window_s": .int(30),
            "walkie_enabled": .bool(true),
            "walkie_cost": .int(15),
            "walkie_arm_s": .int(45),
        ],
        "roles": [
            "show_roles_globally": .bool(false),
            "teammates_know_teams": .bool(true),
            "hunt_structure": .string("teams"),
        ],
        "blown_cover": [
            "enabled": .bool(true),
            "preset": .string("run"),
            "sustain_s": .int(5),
            "pin_s": .int(15),
        ],
        "blind_lobby": ["enabled": .bool(false)],
    ]
}