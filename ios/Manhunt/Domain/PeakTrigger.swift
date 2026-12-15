import Foundation

struct PeakTriggerInput: Equatable {
    var screen: AppScreen
    var phase: MatchPhase
    var role: PlayerRole
}

enum PeakTrigger {
    /// Decides which peak moment fires between two app snapshots, if any.
    /// Priority: results screen → role assignment → lobby-to-live enter.
    static func peak(from: PeakTriggerInput, to: PeakTriggerInput) -> PeakKind? {
        if to.screen == .results, from.screen != .results {
            return .end
        }
        if isNewRoleAssignment(from: from.role, to: to.role) {
            return .roleReveal
        }
        if from.screen == .lobby, to.screen == .live {
            return .start
        }
        return nil
    }

    private static func isNewRoleAssignment(from: PlayerRole, to: PlayerRole) -> Bool {
        guard from == .unassigned else { return false }
        return to == .hider || to == .seeker
    }
}