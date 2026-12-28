import Foundation
import UIKit

#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

/// App Store age-category check for US / Texas distribution (SB 2420).
/// Store data is used only for this gate and is not persisted.
enum StoreAgeRange {
    enum Decision: Equatable {
        case allow
        case under13
        case sharingRequired
        case unavailable
    }

    /// Maps a Declared Age Range lower bound onto TagSprint's 13+ rule.
    /// A nil lower bound means the shared range is under the first gate (13).
    static func decision(lowerBound: Int?) -> Decision {
        guard let lowerBound else { return .under13 }
        return lowerBound < 13 ? .under13 : .allow
    }

    @MainActor
    static func evaluate() async -> Decision {
        #if canImport(DeclaredAgeRange)
        if #available(iOS 26.0, *) {
            return await requestFromStore()
        }
        #endif
        return .unavailable
    }

    #if canImport(DeclaredAgeRange)
    @available(iOS 26.0, *)
    @MainActor
    private static func requestFromStore() async -> Decision {
        guard let presenter = rootViewController() else { return .unavailable }
        do {
            let response = try await AgeRangeService.shared.requestAgeRange(
                ageGates: 13,
                16,
                18,
                in: presenter
            )
            switch response {
            case let .sharing(range):
                return decision(lowerBound: range.lowerBound)
            case .declinedSharing:
                // Texas and other regulated regions require the store category.
                if #available(iOS 26.2, *) {
                    let eligible = (try? await AgeRangeService.shared.isEligibleForAgeFeatures) ?? false
                    if eligible {
                        return .sharingRequired
                    }
                }
                return .unavailable
            @unknown default:
                return .unavailable
            }
        } catch {
            // TODO: distinguish sandbox / network failures from a hard deny once
            // device SIWA + Declared Age Range is tested on a Texas Apple Account.
            return .unavailable
        }
    }
    #endif

    @MainActor
    private static func rootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        return window?.rootViewController
    }
}