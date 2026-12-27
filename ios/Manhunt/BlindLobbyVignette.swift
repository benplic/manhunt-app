import SwiftUI

/// Incognito Blind Lobby atmosphere: deeper ink wash plus soft edge vignette. No blur or glass.
struct BlindLobbyVignette: View {
    var active: Bool
    /// One-shot stronger edges when the host enables Blind Lobby.
    var intensify: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Slightly cooler ink wash behind roster content (low opacity so text stays readable).
    private static let deeperInk = Color(red: 0.038, green: 0.048, blue: 0.042)
    private static let washOpacity = 0.14

    private var edgeStrength: Double {
        let base = 0.34
        let boosted = 0.58
        return intensify ? boosted : base
    }

    var body: some View {
        if active {
            ZStack {
                Self.deeperInk
                    .opacity(Self.washOpacity)
                    .ignoresSafeArea()

                edgeVignette
                    .ignoresSafeArea()
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(reduceMotion ? nil : HuntMotion.ui, value: intensify)
        }
    }

    private var edgeVignette: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(edgeStrength), .clear],
                startPoint: .top,
                endPoint: .center
            )
            LinearGradient(
                colors: [Color.black.opacity(edgeStrength), .clear],
                startPoint: .bottom,
                endPoint: .center
            )
            LinearGradient(
                colors: [Color.black.opacity(edgeStrength * 0.85), .clear],
                startPoint: .leading,
                endPoint: .center
            )
            LinearGradient(
                colors: [Color.black.opacity(edgeStrength * 0.85), .clear],
                startPoint: .trailing,
                endPoint: .center
            )
        }
    }
}