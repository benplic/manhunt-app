import SwiftUI

struct ResultsView: View {
    @Environment(AppStore.self) private var store
    /// The event log starts folded away so the scores stay on top. A tap opens it.
    @State private var eventLogOpen = false

    var body: some View {
        let result = store.match?.snapshot.result
        let winner = result?.winner ?? "none"
        return ScrollView {
            VStack(alignment: .leading, spacing: HuntSpacing.md) {
                HuntButton(title: "Home", haptic: .light, action: store.leaveResults)
                    .accessibilityIdentifier("back-home")
                HuntButton(title: "Rematch", haptic: .medium, action: store.rematch)
                    .accessibilityIdentifier("rematch")
                Text(PeakCopy.endTitle(winner: winner == "none" ? nil : winner))
                    .huntResultsPeakTitleStyle()
                    .accessibilityIdentifier(HuntMatchedNav.resultsTitle)
                Text(store.mapArena.name)
                    .font(HuntFont.title(40))
                    .foregroundStyle(HuntColor.paper)
                Text(result?.reason ?? "The host ended the hunt.")
                    .foregroundStyle(HuntColor.muted)

                Text("LEADERBOARD")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(HuntColor.muted)
                VStack(spacing: HuntSpacing.xs) {
                    ForEach(Array(ranked.enumerated()), id: \.element.id) { index, player in
                        HStack {
                            Text("\(index + 1)")
                                .font(.headline.monospacedDigit())
                                .frame(width: 24, alignment: .leading)
                                .foregroundStyle(HuntColor.signal)
                            PlayerAvatar(name: player.name, playerID: player.id, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(player.name)
                                        .font(.body.weight(.semibold))
                                    if player.isHost {
                                        Image(systemName: "crown.fill")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(HuntColor.signal)
                                            .accessibilityLabel("Host")
                                    }
                                }
                                if RoleChrome.showsRoleLabels(huntStructure: store.match?.snapshot.huntStructure),
                                   player.role != .unassigned {
                                    Text(player.role.rawValue)
                                        .font(.caption)
                                        .foregroundStyle(HuntColor.muted)
                                }
                            }
                            Spacer()
                            Text("\(player.earned)")
                                .font(.headline.monospacedDigit())
                        }
                        .foregroundStyle(HuntColor.paper)
                        .padding(HuntSpacing.sm)
                        .background(HuntColor.inkRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                if !store.timeline.isEmpty {
                    DisclosureGroup(isExpanded: $eventLogOpen) {
                        VStack(alignment: .leading, spacing: HuntSpacing.xs) {
                            ForEach(TimelineOrder.sorted(store.timeline)) { event in
                                HStack(alignment: .top, spacing: HuntSpacing.xs) {
                                    Circle().fill(HuntColor.signal).frame(width: 6, height: 6).padding(.top, 6)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.type.replacingOccurrences(of: "_", with: " "))
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(HuntColor.muted)
                                        Text(event.payload.text ?? event.type)
                                    }
                                }
                                .font(.subheadline)
                                .foregroundStyle(HuntColor.paper)
                            }
                        }
                        .padding(.top, HuntSpacing.xs)
                    } label: {
                        Text("EVENT LOG (\(store.timeline.count))")
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(HuntColor.muted)
                    }
                    .tint(HuntColor.muted)
                    .accessibilityIdentifier("results-event-log")
                }
            }
            .padding(HuntSpacing.md)
            .padding(HuntSpacing.xxs)
        }
        .background(HuntColor.ink)
    }

    private var ranked: [VisualPlayer] {
        store.players.sorted { $0.earned > $1.earned }
    }

}
