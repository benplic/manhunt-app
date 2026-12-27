import SwiftUI

/// Shared-element anchors for play-path continuity. IDs are kept for tests and future
/// `matchedGeometryEffect` wiring if navigation ever shares one persistent hierarchy.
enum HuntMatchedNav {
    static let joinCode = "hunt.joinCode"
    static let resultsTitle = "hunt.resultsTitle"

    /// End peak headline size in `HuntPeakOverlay`; Results winner line uses the same scale.
    static let resultsTitlePointSize: CGFloat = 44

    // RootView swaps full screens with `switch store.screen` (Home → Lobby → Results), not
    // NavigationStack pushes. When the previous screen is removed from the tree, SwiftUI cannot
    // interpolate `matchedGeometryEffect` between views that never coexist. We use visual twins
    // (shared typography and surfaces) instead of rewriting RootView around NavigationStack.
}

/// Join field on Home and lobby `CodeReadout` share one monospaced chip look.
enum HuntJoinCodeChrome {
    static let fontSize: CGFloat = 28
    static let tracking: CGFloat = 1.2
    static let cornerRadius: CGFloat = 12
    static let chipWidth: CGFloat = 40
    static let chipHeight: CGFloat = 52
    static let fill = HuntColor.ink
    static let stroke = HuntColor.line

    static var font: Font {
        .system(size: fontSize, weight: .semibold, design: .monospaced)
    }
}

extension View {
    /// Winner headline on Results — typographic twin of the end hunt peak title.
    func huntResultsPeakTitleStyle() -> some View {
        font(HuntFont.title(HuntMatchedNav.resultsTitlePointSize))
            .tracking(HuntFont.titleTracking(for: HuntMatchedNav.resultsTitlePointSize))
            .foregroundStyle(HuntColor.paper)
            .multilineTextAlignment(.leading)
    }

    func huntJoinCodeTypography() -> some View {
        font(HuntJoinCodeChrome.font)
            .tracking(HuntJoinCodeChrome.tracking)
            .foregroundStyle(HuntColor.paper)
    }
}