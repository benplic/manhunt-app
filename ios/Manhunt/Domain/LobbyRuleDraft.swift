import Foundation

/// Host-editable rules in the lobby. Limits mirror RANGES in server/app/presets/classic.py,
/// which is the authority: the server rejects anything outside them with VALIDATION_FAILED.
/// Mirror of web/src/game/lobbyRules.ts.
struct LobbyRuleDraft: Equatable {
    static let headStartRange = 15...600
    static let timeLimitMinutesRange = 5...180
    static let revealIntervalRange = 20...600
    static let pulseVolumeOptions = ["bubble", "cone"]
    static let blownCoverPresets = ["speedwalk", "jog", "run", "never"]
    static let huntStructureOptions = IncognitoPackChrome.huntStructureValues
    static let mapModeOptions = IncognitoPackChrome.mapModeValues

    var headStartS: Int
    var timeLimitMinutes: Int
    /// Nil when hider reveals are off in this match, so there is no interval to edit.
    var revealIntervalS: Int?
    /// Incognito-only lobby toggles; nil when the match is Classic QR.
    var showRolesGlobally: Bool?
    var teammatesKnowTeams: Bool?
    var friendlyFire: Bool?
    var pulseVolume: String?
    var blownCoverPreset: String?
    var huntStructure: String?
    var mapMode: String?

    init(
        headStartS: Int,
        timeLimitMinutes: Int,
        revealIntervalS: Int?,
        showRolesGlobally: Bool? = nil,
        teammatesKnowTeams: Bool? = nil,
        friendlyFire: Bool? = nil,
        pulseVolume: String? = nil,
        blownCoverPreset: String? = nil,
        huntStructure: String? = nil,
        mapMode: String? = nil
    ) {
        self.headStartS = headStartS
        self.timeLimitMinutes = timeLimitMinutes
        self.revealIntervalS = revealIntervalS
        self.showRolesGlobally = showRolesGlobally
        self.teammatesKnowTeams = teammatesKnowTeams
        self.friendlyFire = friendlyFire
        self.pulseVolume = pulseVolume
        self.blownCoverPreset = blownCoverPreset
        self.huntStructure = huntStructure
        self.mapMode = mapMode
    }

    init(timers: TimersDTO?, showRolesGlobally: Bool? = nil) {
        headStartS = timers?.headStartS ?? 60
        timeLimitMinutes = Int(((Double(timers?.timeLimitS ?? 1800)) / 60).rounded())
        revealIntervalS = timers?.revealIntervalS
        self.showRolesGlobally = showRolesGlobally
        teammatesKnowTeams = nil
        friendlyFire = nil
        pulseVolume = nil
        blownCoverPreset = nil
        huntStructure = nil
        mapMode = nil
    }

    /// Incognito lobby editor: merge create-time overrides with built-in preset defaults.
    static func incognitoLobby(
        timers: TimersDTO?,
        hostOverrides: [String: [String: RuleValue]],
        mapModeFromServer: String? = nil
    ) -> LobbyRuleDraft {
        let merged = Self.mergedIncognitoOverrides(hostOverrides)
        var draft = LobbyRuleDraft(timers: timers)
        draft.showRolesGlobally = Self.boolValue(module: "roles", field: "show_roles_globally", in: merged)
        draft.teammatesKnowTeams = Self.boolValue(module: "roles", field: "teammates_know_teams", in: merged)
        draft.friendlyFire = Self.boolValue(module: "tag_policy", field: "friendly_fire", in: merged)
        draft.pulseVolume = Self.stringValue(module: "tag_policy", field: "volume", in: merged)
        draft.blownCoverPreset = Self.stringValue(module: "blown_cover", field: "preset", in: merged)
        draft.huntStructure = IncognitoPackChrome.huntStructure(in: merged)
        draft.mapMode = mapModeFromServer ?? IncognitoPackChrome.mapMode(in: merged)
        return draft
    }

    static func mergedIncognitoOverrides(_ hostOverrides: [String: [String: RuleValue]]) -> [String: [String: RuleValue]] {
        var merged = BuiltInPreset.moduleOverrides(presetID: "incognito")
        for (moduleID, fields) in hostOverrides {
            var module = merged[moduleID] ?? [:]
            for (key, value) in fields {
                module[key] = value
            }
            merged[moduleID] = module
        }
        return merged
    }

    static func pulseVolume(from hostOverrides: [String: [String: RuleValue]]) -> String {
        let merged = mergedIncognitoOverrides(hostOverrides)
        return stringValue(module: "tag_policy", field: "volume", in: merged) ?? "bubble"
    }

    /// One message per field that is out of range. Empty means the draft can be sent.
    var errors: [String] { errors(against: nil) }

    /// With `current`, only changed fields are checked. A match with head start off reports
    /// 0 seconds, which is outside the editable range and must not block an unrelated edit.
    func errors(against current: LobbyRuleDraft?) -> [String] {
        var found: [String] = []
        if current?.headStartS != headStartS, !Self.headStartRange.contains(headStartS) {
            found.append("Head start must be between \(Self.headStartRange.lowerBound) and \(Self.headStartRange.upperBound).")
        }
        if current?.timeLimitMinutes != timeLimitMinutes, !Self.timeLimitMinutesRange.contains(timeLimitMinutes) {
            found.append("Time limit must be between \(Self.timeLimitMinutesRange.lowerBound) and \(Self.timeLimitMinutesRange.upperBound).")
        }
        if let interval = revealIntervalS, interval != current?.revealIntervalS,
           !Self.revealIntervalRange.contains(interval) {
            found.append("Reveal interval must be between \(Self.revealIntervalRange.lowerBound) and \(Self.revealIntervalRange.upperBound).")
        }
        if let volume = pulseVolume, !Self.pulseVolumeOptions.contains(volume) {
            found.append("Pulse volume must be bubble or cone.")
        }
        if let preset = blownCoverPreset, !Self.blownCoverPresets.contains(preset) {
            found.append("Blown cover preset is not valid.")
        }
        if let structure = huntStructure, structure != current?.huntStructure,
           !Self.huntStructureOptions.contains(structure) {
            found.append("Hunt structure is not valid.")
        }
        if let mode = mapMode, mode != current?.mapMode, !Self.mapModeOptions.contains(mode) {
            found.append("Map mode is not valid.")
        }
        return found
    }

    /// Only the fields that changed, shaped for POST /v1/games/{id}/rules. Nil when nothing changed.
    func overrides(against current: LobbyRuleDraft) -> [String: [String: RuleValue]]? {
        var result: [String: [String: RuleValue]] = [:]
        if headStartS != current.headStartS {
            result["head_start"] = ["duration": .int(headStartS)]
        }
        if timeLimitMinutes != current.timeLimitMinutes {
            result["win"] = ["time_limit": .int(timeLimitMinutes)]
        }
        if let interval = revealIntervalS, interval != current.revealIntervalS {
            result["reveal_fuzzy"] = ["interval": .int(interval)]
        }
        if let showRoles = showRolesGlobally, showRoles != current.showRolesGlobally {
            var roles = result["roles"] ?? [:]
            roles["show_roles_globally"] = .bool(showRoles)
            result["roles"] = roles
        }
        if let teammates = teammatesKnowTeams, teammates != current.teammatesKnowTeams {
            var roles = result["roles"] ?? [:]
            roles["teammates_know_teams"] = .bool(teammates)
            result["roles"] = roles
        }
        if let friendly = friendlyFire, friendly != current.friendlyFire {
            var tagPolicy = result["tag_policy"] ?? [:]
            tagPolicy["friendly_fire"] = .bool(friendly)
            result["tag_policy"] = tagPolicy
        }
        if let volume = pulseVolume, volume != current.pulseVolume {
            var tagPolicy = result["tag_policy"] ?? [:]
            tagPolicy["volume"] = .string(volume)
            result["tag_policy"] = tagPolicy
        }
        if let preset = blownCoverPreset, preset != current.blownCoverPreset {
            result["blown_cover"] = [
                "enabled": .bool(preset != "never"),
                "preset": .string(preset),
            ]
        }
        if let structure = huntStructure, structure != current.huntStructure {
            var roles = result["roles"] ?? [:]
            roles["hunt_structure"] = .string(structure)
            result["roles"] = roles
        }
        if let mode = mapMode, mode != current.mapMode {
            result["map_mode"] = ["mode": .string(mode)]
        }
        return result.isEmpty ? nil : result
    }

    private static func boolValue(
        module: String,
        field: String,
        in merged: [String: [String: RuleValue]]
    ) -> Bool? {
        guard let value = merged[module]?[field], case let .bool(flag) = value else { return nil }
        return flag
    }

    private static func stringValue(
        module: String,
        field: String,
        in merged: [String: [String: RuleValue]]
    ) -> String? {
        guard let value = merged[module]?[field], case let .string(raw) = value else { return nil }
        return raw
    }
}