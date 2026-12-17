import SwiftUI

/// Small, muted version and build label. Shown on Home and on the sign-in screen.
struct BuildNumberLabel: View {
    let identifier: String

    var body: some View {
        Text(BuildInfo.current)
            .font(.caption2.monospacedDigit())
            .foregroundStyle(HuntColor.muted.opacity(0.6))
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityIdentifier(identifier)
    }
}
