import Foundation

/// Client-side pulse bubble rules. Mirrors Incognito `tag_policy.radius_m` default (3 m).
enum PulseTagRules {
    static let defaultBubbleRadiusM = 3.0

    /// In-bubble UWB candidates sorted nearest-first for POST `/tags/pulse`.
    static func inBubbleCandidates(
        distances: [UUID: Double],
        radiusM: Double = defaultBubbleRadiusM
    ) -> [(UUID, Double)] {
        distances.compactMap { id, rangeM in
            guard rangeM.isFinite, rangeM >= 0, rangeM <= radiusM else { return nil }
            return (id, rangeM)
        }
        .sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return lhs.0.uuidString < rhs.0.uuidString
        }
    }

    static func pulseEnabled(
        distances: [UUID: Double],
        radiusM: Double = defaultBubbleRadiusM
    ) -> Bool {
        !inBubbleCandidates(distances: distances, radiusM: radiusM).isEmpty
    }
}