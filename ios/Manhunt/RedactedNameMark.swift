import SwiftUI

/// Tape-style bar shown in place of another player's display name during Blind Lobby.
struct RedactedNameMark: View {
    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(HuntColor.line.opacity(0.95))
                .frame(width: 128, height: 16)

            // Diagonal hatch reads as censored tape without relying on blur.
            Canvas { context, size in
                var stripe = Path()
                let step: CGFloat = 7
                var offset: CGFloat = -size.height
                while offset < size.width + size.height {
                    stripe.move(to: CGPoint(x: offset, y: 0))
                    stripe.addLine(to: CGPoint(x: offset + size.height, y: size.height))
                    offset += step
                }
                context.stroke(
                    stripe,
                    with: .color(HuntColor.ink.opacity(0.35)),
                    lineWidth: 1.5
                )
            }
            .frame(width: 128, height: 16)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .accessibilityLabel(LobbyCopy.redactedPlayer)
    }
}