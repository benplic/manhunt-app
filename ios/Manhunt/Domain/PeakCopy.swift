import Foundation

/// Title and hint strings for hunt peak overlays.
enum PeakCopy {
    static func startTitle(presetId: String?) -> String { "HUNT STARTED" }

    static func roleTitle(role: PlayerRole) -> String {
        switch role {
        case .hider: "HIDER"
        case .seeker: "SEEKER"
        case .unassigned: "READY"
        }
    }

    static func roleDutyHint(role: PlayerRole) -> String {
        switch role {
        case .hider: "Run. Stay dark."
        case .seeker: "Find them."
        case .unassigned: ""
        }
    }

    static func endTitle(winner: String?) -> String {
        switch winner?.lowercased() {
        case "hiders", "hider": "HIDERS WIN"
        case "seekers", "seeker": "SEEKERS WIN"
        case .none: "HUNT OVER"
        default: "HUNT OVER"
        }
    }
}