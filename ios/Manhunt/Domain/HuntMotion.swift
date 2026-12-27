import SwiftUI

/// Shared motion presets. Critically damped by default (Apple / Emil: no bounce on chrome).
enum HuntMotion {
    static func allowsTravel(reduceMotion: Bool) -> Bool { !reduceMotion }

    static func entranceScale(reduceMotion: Bool) -> CGFloat {
        reduceMotion ? 1 : 0.96
    }

    static var press: Animation {
        .spring(response: 0.22, dampingFraction: 1.0)
    }

    static var ui: Animation {
        .spring(response: 0.32, dampingFraction: 1.0)
    }

    static var sheet: Animation {
        .spring(response: 0.30, dampingFraction: 0.92)
    }

    static var peakEnter: Animation {
        .spring(response: 0.35, dampingFraction: 1.0)
    }

    static var peakExit: Animation {
        .spring(response: 0.22, dampingFraction: 1.0)
    }
}