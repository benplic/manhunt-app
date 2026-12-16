import Foundation

/// Announcement shown to every lobby member (host and players) when the server reshuffles roles.
/// The server bumps `roles_shuffle_seq` on each random assignment; comparing it between two
/// snapshots is the only trigger, so a reconnect or a plain refresh never replays the banner.
struct RolesShuffleNotice: Equatable {
    /// Strictly increases, so a second shuffle with the same text still re-fires haptics.
    var seq: Int
    var title: String
    /// Own role, or nil where role labels are never shown (free-for-all, ring).
    var detail: String?

    static let title = "Roles shuffled"

    /// Returns a notice only when the lobby sequence advanced between two snapshots.
    static func make(previous: PlayerViewDTO?, next: PlayerViewDTO) -> RolesShuffleNotice? {
        guard next.phase == .lobby,
              let previous,
              previous.phase == .lobby,
              let before = previous.rolesShuffleSeq,
              let after = next.rolesShuffleSeq,
              after > before
        else { return nil }
        return RolesShuffleNotice(seq: after, title: title, detail: detail(for: next))
    }

    private static func detail(for view: PlayerViewDTO) -> String? {
        guard RoleChrome.showsRoleLabels(huntStructure: view.huntStructure) else {
            return "Everyone was reassigned."
        }
        switch view.you.role {
        case .hider: return "You are a hider."
        case .seeker: return "You are a seeker."
        case .unassigned: return "You are not on a team yet."
        }
    }
}

/// Where role labels may appear. Free-for-all and Assigned Targets (ring) have no teams.
enum RoleChrome {
    static func showsRoleLabels(huntStructure: String?) -> Bool {
        (huntStructure ?? "teams") == "teams"
    }
}
