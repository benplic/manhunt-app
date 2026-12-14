import Foundation

/// Host-facing Incognito pack fields (hunt structure, map mode) for create + lobby chrome.
enum IncognitoPackChrome {
    static let huntStructureOptions: [(value: String, label: String)] = [
        ("teams", "Teams"),
        ("ffa", "Free for all"),
        ("assigned_targets", "Assigned targets"),
    ]

    static let mapModeOptions: [(value: String, label: String)] = [
        ("dark", "Dark"),
        ("quiet", "Quiet classic"),
        ("full", "Full classic"),
    ]

    static let huntStructureValues = huntStructureOptions.map(\.value)
    static let mapModeValues = mapModeOptions.map(\.value)

    static func huntStructure(in modules: [VisualModule]) -> String {
        enumValue(moduleID: "roles", rowID: "hunt_structure", in: modules) ?? "teams"
    }

    static func mapMode(in modules: [VisualModule]) -> String {
        enumValue(moduleID: "map_mode", rowID: "mode", in: modules) ?? "dark"
    }

    static func huntStructure(in merged: [String: [String: RuleValue]]) -> String {
        stringValue(module: "roles", field: "hunt_structure", in: merged) ?? "teams"
    }

    static func mapMode(in merged: [String: [String: RuleValue]]) -> String {
        stringValue(module: "map_mode", field: "mode", in: merged) ?? "dark"
    }

    static func setHuntStructure(_ value: String, modules: inout [VisualModule]) {
        setEnumValue(moduleID: "roles", rowID: "hunt_structure", to: value, modules: &modules)
    }

    static func setMapMode(_ value: String, modules: inout [VisualModule]) {
        setEnumValue(moduleID: "map_mode", rowID: "mode", to: value, modules: &modules)
    }

    private static func enumValue(moduleID: String, rowID: String, in modules: [VisualModule]) -> String? {
        guard let module = modules.first(where: { $0.id == moduleID }),
              let row = module.rows.first(where: { $0.id == rowID }),
              case let .options(_, values) = row.control,
              values.indices.contains(row.choice)
        else { return nil }
        return values[row.choice]
    }

    private static func setEnumValue(
        moduleID: String,
        rowID: String,
        to value: String,
        modules: inout [VisualModule]
    ) {
        guard let mIdx = modules.firstIndex(where: { $0.id == moduleID }),
              let rIdx = modules[mIdx].rows.firstIndex(where: { $0.id == rowID }),
              case let .options(_, values) = modules[mIdx].rows[rIdx].control,
              let choice = values.firstIndex(of: value)
        else { return }
        modules[mIdx].rows[rIdx].choice = choice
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