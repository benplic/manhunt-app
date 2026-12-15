import Foundation

enum PeakKind: Equatable {
    case start
    case roleReveal
    case end

    var durationSeconds: TimeInterval {
        switch self {
        case .start: 1.4
        case .roleReveal: 1.8
        case .end: 1.5
        }
    }

    var earlyDismissAfterSeconds: TimeInterval { 0.4 }

    var audioResourceName: String {
        switch self {
        case .start: "peak_start"
        case .roleReveal: "peak_role"
        case .end: "peak_end"
        }
    }
}