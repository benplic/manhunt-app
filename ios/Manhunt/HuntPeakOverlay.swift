import SwiftUI
import UIKit

enum PeakAccent: Equatable {
    case neutral
    case hider
    case seeker
    case signal

    var edgeColor: Color {
        switch self {
        case .neutral: HuntColor.line
        case .hider: HuntColor.hider
        case .seeker: HuntColor.seeker
        case .signal: HuntColor.signal
        }
    }
}

struct PeakAnnouncement: Equatable, Identifiable {
    var id: UUID
    var kind: PeakKind
    var title: String
    var subtitle: String?
    var accent: PeakAccent
}

/// Full-screen hunt peak shell (start / role / end). Stays mounted through fade-out like tag alerts.
struct HuntPeakOverlay: View {
    var announcement: PeakAnnouncement?
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Content on screen. Kept after `announcement` clears so exit can animate.
    @State private var shown: PeakAnnouncement?
    @State private var visible = false
    @State private var underlineProgress: CGFloat = 0
    /// Blocks map taps until copy has been readable, then tap-through.
    @State private var blocksInteraction = false
    @State private var sequenceTask: Task<Void, Never>?

    private static let fadeOutSeconds: Double = 0.35

    var body: some View {
        ZStack {
            if let shown {
                HuntColor.ink
                    .ignoresSafeArea()
                    .opacity(visible ? 1 : 0)

                edgeWash(for: shown)

                VStack(spacing: 12) {
                    Text(shown.title)
                        .font(HuntFont.title(HuntMatchedNav.resultsTitlePointSize))
                        .tracking(HuntFont.titleTracking(for: HuntMatchedNav.resultsTitlePointSize))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(HuntColor.paper)
                        .shadow(color: .black.opacity(0.85), radius: 10)

                    if shown.kind == .start {
                        signalUnderline
                    }

                    if shown.kind != .start, let subtitle = shown.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 17, weight: .medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(HuntColor.muted)
                    }
                }
                .padding(.horizontal, 32)
                .scaleEffect(visible || reduceMotion ? 1 : HuntMotion.entranceScale(reduceMotion: false))
                .opacity(visible ? 1 : 0)
                .accessibilityElement(children: .combine)
            }
        }
        .animation(reduceMotion ? nil : HuntMotion.peakExit, value: visible)
        .animation(reduceMotion ? nil : HuntMotion.peakExit, value: underlineProgress)
        .allowsHitTesting(blocksInteraction && visible)
        .sensoryFeedback(trigger: announcement?.id) { _, new in
            guard new != nil else { return nil }
            switch announcement?.kind {
            case .roleReveal:
                return .impact(weight: .heavy)
            case .start, .end:
                return .impact(weight: .medium)
            case .none:
                return nil
            }
        }
        .onAppear { update(to: announcement) }
        .onChange(of: announcement) { _, new in update(to: new) }
    }

    private var signalUnderline: some View {
        Capsule()
            .fill(HuntColor.signal)
            .frame(width: max(24, 120 * underlineProgress), height: 3)
            .opacity(Double(underlineProgress))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func edgeWash(for peak: PeakAnnouncement) -> some View {
        switch peak.kind {
        case .start:
            EmptyView()
        case .roleReveal, .end:
            let tint = peak.accent.edgeColor
            let edgeOpacity = visible ? 0.42 : 0.0
            ZStack {
                edgeGlow(color: tint, edgeOpacity: edgeOpacity, start: .top, end: .center)
                edgeGlow(color: tint, edgeOpacity: edgeOpacity, start: .bottom, end: .center)
                edgeGlow(color: tint, edgeOpacity: edgeOpacity, start: .leading, end: .center)
                edgeGlow(color: tint, edgeOpacity: edgeOpacity, start: .trailing, end: .center)
            }
            .ignoresSafeArea()
        }
    }

    private func edgeGlow(
        color: Color,
        edgeOpacity: Double,
        start: UnitPoint,
        end: UnitPoint
    ) -> some View {
        LinearGradient(
            colors: [color.opacity(edgeOpacity), color.opacity(0)],
            startPoint: start,
            endPoint: end
        )
    }

    @MainActor
    private func update(to new: PeakAnnouncement?) {
        sequenceTask?.cancel()

        guard let new else {
            beginExit(callFinished: false)
            return
        }

        shown = new
        blocksInteraction = true
        underlineProgress = reduceMotion ? 1 : 0
        if reduceMotion {
            visible = true
        } else {
            withAnimation(HuntMotion.peakEnter) {
                visible = true
            }
        }

        let subtitleForSpeech = new.kind == .start ? nil : new.subtitle
        let spoken = [new.title, subtitleForSpeech].compactMap { $0 }.joined(separator: ". ")
        UIAccessibility.post(notification: .announcement, argument: spoken)
        HuntPeakAudio.play(resourceName: new.kind.audioResourceName)

        if new.kind == .start, !reduceMotion {
            withAnimation(HuntMotion.peakEnter) {
                underlineProgress = 1
            }
        } else if new.kind == .start {
            underlineProgress = 1
        }

        let kind = new.kind
        let peakID = new.id
        sequenceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(kind.earlyDismissAfterSeconds))
            guard !Task.isCancelled, shown?.id == peakID else { return }
            blocksInteraction = false

            let remaining = max(0, kind.durationSeconds - kind.earlyDismissAfterSeconds)
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, shown?.id == peakID else { return }
            beginExit(callFinished: true)
        }
    }

    @MainActor
    private func beginExit(callFinished: Bool) {
        blocksInteraction = false
        if reduceMotion {
            visible = false
            underlineProgress = 0
        } else {
            withAnimation(HuntMotion.peakExit) {
                visible = false
                underlineProgress = 0
            }
        }

        sequenceTask?.cancel()
        sequenceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.fadeOutSeconds))
            guard !Task.isCancelled else { return }
            shown = nil
            if callFinished {
                onFinished()
            }
        }
    }
}