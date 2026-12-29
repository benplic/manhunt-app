import Foundation

/// Filters the full module schema for Incognito pack editing (create → All rules).
enum IncognitoRulesEditor {
    /// Modules shown when editing Incognito rules without preset management chrome.
    static let moduleIDs: Set<String> = [
        "roles",
        "tag_policy",
        "power_ups",
        "blown_cover",
        "blind_lobby",
        "win",
        "head_start",
    ]

    static let incognitoPowerUpRowPrefixes = [
        "scope_",
        "shield_",
        "listen_",
        "tripwire_",
        "footprints_",
        "walkie_",
    ]

    /// Rows that only appear when editing an Incognito pack, not Classic presets.
    private static let classicHiddenPowerUpRowPrefixes = [
        "scope_",
        "listen_",
        "tripwire_",
        "footprints_",
        "walkie_",
    ]

    static func showsModule(_ moduleID: String, incognitoPackRulesOnly: Bool) -> Bool {
        guard incognitoPackRulesOnly else { return true }
        return moduleIDs.contains(moduleID)
    }

    static func showsPowerUpRow(_ rowID: String, incognitoPackRulesOnly: Bool) -> Bool {
        if !incognitoPackRulesOnly {
            if rowID == "shield_pulse_block" { return false }
            if classicHiddenPowerUpRowPrefixes.contains(where: { rowID.hasPrefix($0) }) {
                return false
            }
            return true
        }
        if rowID == "enabled" { return true }
        return incognitoPowerUpRowPrefixes.contains { rowID.hasPrefix($0) }
    }

    static func showsRow(
        moduleID: String,
        rowID: String,
        incognitoPackRulesOnly: Bool
    ) -> Bool {
        guard incognitoPackRulesOnly else { return true }
        if moduleID == "power_ups" {
            return showsPowerUpRow(rowID, incognitoPackRulesOnly: true)
        }
        return showsModule(moduleID, incognitoPackRulesOnly: true)
    }
}