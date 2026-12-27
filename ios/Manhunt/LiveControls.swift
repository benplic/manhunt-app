import SwiftUI

/// Bottom-left flashlight control above the live dock.
struct LiveControls: View {
    var flashlightOn: Bool
    var onToggleFlashlight: () -> Void

    var body: some View {
        HStack(alignment: .bottom) {
            Button(action: onToggleFlashlight) {
                Image(systemName: flashlightOn ? "flashlight.on.fill" : "flashlight.off.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 52, height: 52)
                    .background(
                        flashlightOn ? HuntColor.paper : Color.black.opacity(0.68),
                        in: Circle()
                    )
                    .overlay(
                        Circle().stroke(
                            flashlightOn ? HuntColor.signal : HuntColor.line,
                            lineWidth: flashlightOn ? 2 : 1
                        )
                    )
                    .foregroundStyle(flashlightOn ? HuntColor.ink : HuntColor.paper)
                    .shadow(
                        color: flashlightOn ? HuntColor.signal.opacity(0.55) : .clear,
                        radius: 10
                    )
                    .animation(.snappy, value: flashlightOn)
            }
            .buttonStyle(.huntPress(.medium))
            .accessibilityLabel(flashlightOn ? "Turn flashlight off" : "Turn flashlight on")
            .accessibilityIdentifier("flashlight-button")
            Spacer(minLength: 0)
        }
    }
}