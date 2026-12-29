import Foundation

/// Drops create/lobby override keys that are not on the chosen built-in preset defaults.
enum PresetPackFilter {
    static func filter(
        _ overrides: [String: [String: RuleValue]],
        presetID: String
    ) -> [String: [String: RuleValue]] {
        let own = allowedKeys(presetID: presetID)
        let other = allowedKeys(presetID: presetID == "incognito" ? "classic" : "incognito")
        var result: [String: [String: RuleValue]] = [:]
        for (moduleID, fields) in overrides {
            let ownKeys = own[moduleID]
            let otherKeys = other[moduleID]
            if ownKeys == nil, otherKeys != nil {
                continue
            }
            guard let ownKeys else {
                result[moduleID] = fields
                continue
            }
            let kept = fields.filter { key, _ in
                if ownKeys.contains(key) { return true }
                if otherKeys?.contains(key) == true { return false }
                return true
            }
            if !kept.isEmpty {
                result[moduleID] = kept
            }
        }
        return result
    }

  /// Module field names mirrored from `server/app/presets/classic.py` and `incognito.py`.
    private static func allowedKeys(presetID: String) -> [String: Set<String>] {
        switch presetID {
        case "incognito":
            return incognitoKeys
        default:
            return classicKeys
        }
    }

    private static let classicKeys: [String: Set<String>] = [
        "roles": ["mode", "seeker_count"],
        "head_start": ["enabled", "duration", "seeker_lock"],
        "reveal_fuzzy": [
            "enabled", "location_mode", "persistence", "interval", "display", "fuzz",
            "hints_enabled", "hints_persistence", "hints_interval",
        ],
        "reveal_seekers": [
            "enabled", "location_mode", "persistence", "interval", "display", "fuzz",
            "hints_enabled", "hints_persistence", "hints_interval",
        ],
        "tag_policy": ["method", "radius_m", "result", "pairing_m"],
        "zone_policy": [
            "margin_m", "oob_countdown", "hider_oob_penalty", "seeker_oob_penalty",
            "safe_visit", "safe_cooldown", "safe_remove_after",
        ],
        "zone_shrink": ["enabled", "every", "shrink_to", "min_radius_m"],
        "floors": [
            "enforced", "wrong_floor_countdown", "hider_penalty", "seeker_penalty", "unknown_grace_s",
        ],
        "signal_loss": ["enabled", "silence", "penalty_after", "penalty"],
        "win": ["condition", "time_limit"],
        "hot_cold": ["enabled", "interval"],
        "points": [
            "survival_s", "survival_points", "close_m", "escape_m", "close_hold_s",
            "close_call_points", "others_tagged_points", "taunt_enabled", "taunt_s", "taunt_cooldown",
        ],
        "power_ups": [
            "enabled", "ghost_enabled", "ghost_cost", "decoy_enabled", "decoy_cost",
            "radar_enabled", "radar_cost", "jammer_enabled", "jammer_cost", "shield_enabled", "shield_cost",
            "rescue_enabled", "rescue_cost", "rescue_duration", "create_safe_enabled", "create_safe_cost",
            "create_safe_radius_m", "scan_enabled", "scan_cost", "scan_radius_m", "scan_count",
            "tracker_enabled", "tracker_cost", "lockdown_enabled", "lockdown_cost", "move_safe_enabled",
            "move_safe_cost", "shrink_now_enabled", "shrink_now_cost", "scope_enabled", "scope_cost",
            "scope_radius_m",
        ],
        "effects": [],
        "blind_lobby": ["enabled"],
        "map_mode": ["mode"],
        "blown_cover": ["enabled", "preset", "sustain_s", "pin_s"],
    ]

    private static let incognitoKeys: [String: Set<String>] = [
        "roles": ["mode", "seeker_count", "show_roles_globally", "teammates_know_teams", "hunt_structure"],
        "head_start": ["enabled", "duration", "seeker_lock"],
        "reveal_fuzzy": [
            "enabled", "location_mode", "persistence", "interval", "display", "fuzz",
            "hints_enabled", "hints_persistence", "hints_interval",
        ],
        "reveal_seekers": [
            "enabled", "location_mode", "persistence", "interval", "display", "fuzz",
            "hints_enabled", "hints_persistence", "hints_interval",
        ],
        "tag_policy": [
            "method", "radius_m", "pulse_cooldown_s", "volume", "cone_half_angle_deg",
            "friendly_fire", "result", "pairing_m",
        ],
        "zone_policy": [
            "margin_m", "oob_countdown", "hider_oob_penalty", "seeker_oob_penalty",
            "safe_visit", "safe_cooldown", "safe_remove_after",
        ],
        "zone_shrink": ["enabled", "every", "shrink_to", "min_radius_m"],
        "floors": [
            "enforced", "wrong_floor_countdown", "hider_penalty", "seeker_penalty", "unknown_grace_s",
        ],
        "signal_loss": ["enabled", "silence", "penalty_after", "penalty"],
        "win": ["condition", "time_limit"],
        "hot_cold": ["enabled", "interval"],
        "points": [
            "survival_s", "survival_points", "close_m", "escape_m", "close_hold_s",
            "close_call_points", "others_tagged_points", "taunt_enabled", "taunt_s", "taunt_cooldown",
        ],
        "power_ups": [
            "enabled", "scope_enabled", "scope_cost", "scope_radius_m", "shield_enabled", "shield_cost",
            "shield_pulse_block", "listen_enabled", "listen_cost", "listen_duration", "tripwire_enabled",
            "tripwire_cost", "tripwire_duration", "tripwire_max_active", "tripwire_inner_m", "tripwire_outer_m",
            "footprints_enabled", "footprints_cost", "footprints_window_s", "walkie_enabled", "walkie_cost",
            "walkie_arm_s",
        ],
        "effects": [],
        "blind_lobby": ["enabled"],
        "map_mode": ["mode"],
        "blown_cover": ["enabled", "preset", "sustain_s", "pin_s"],
    ]
}