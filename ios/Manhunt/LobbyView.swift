import SwiftUI
import UIKit

struct LobbyView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmLeave = false
    @State private var pendingBlock: PendingBlock?
    @State private var editing: LobbyEditKind?
    /// Fires selection haptic when the host turns Blind Lobby on.
    @State private var blindLobbyEnablePulse = 0
    /// One-shot stronger vignette edges on enable (skipped when Reduce Motion is on).
    @State private var vignetteIntensify = false

    var body: some View {
        @Bindable var store = store
        let blindLobbyOn = store.match?.snapshot.blindLobby == true
        return ZStack {
            BlindLobbyVignette(active: blindLobbyOn, intensify: vignetteIntensify)
            ScrollView {
            VStack(alignment: .leading, spacing: HuntSpacing.md) {
                ScreenHeader(
                    title: store.isHost ? "Your lobby" : "Joined",
                    subtitle: lobbySubtitle,
                    onBack: { confirmLeave = true }
                )

                CodeReadout(code: store.joinCode)
                    .frame(maxWidth: .infinity)

                if let inviteURL = store.inviteURL {
                    VStack(alignment: .leading, spacing: HuntSpacing.xs) {
                        Text("Invite")
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(HuntColor.muted)
                        QRCodeView(token: inviteURL.absoluteString)
                            .frame(width: 180, height: 180)
                            .frame(maxWidth: .infinity)
                        LobbyInviteLinkRow(url: inviteURL) { store.presentNote($0) }
                            .accessibilityIdentifier("lobby-invite-link-row")
                    }
                }

                HStack {
                    Label("\(store.lobbyPlayerCount) players", systemImage: "person.2")
                    Spacer()
                    Text(hostingSubtitle(blindLobbyOn: blindLobbyOn))
                }
                .font(.subheadline)
                .foregroundStyle(HuntColor.muted)

                if let timers = store.match?.snapshot.timers {
                    Text(RulesSummary.line(timers: timers))
                        .font(.footnote)
                        .foregroundStyle(HuntColor.muted)
                }

                if let floors = store.match?.snapshot.arena?.floors, !floors.isEmpty {
                    LobbyFloorPicker(floors: floors, selection: $store.reportedFloorId) { id in
                        store.setReportedFloorId(id)
                    }
                }

                if TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod) {
                    Text(LobbyCopy.incognitoArriveTip)
                        .font(.footnote)
                        .foregroundStyle(HuntColor.muted)
                        .accessibilityIdentifier("lobby-incognito-tip")
                }

                if store.match?.snapshot.you.proximityWarning == true {
                    Text(LobbyCopy.proximityWarning)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HuntColor.warning)
                        .accessibilityIdentifier("lobby-proximity-warning")
                }

                if Self.showBlindLobbyControls(store: store) {
                    VStack(alignment: .leading, spacing: HuntSpacing.xs) {
                        if store.isHost, store.lobbyPlayerCount == 1,
                           store.match?.snapshot.blindLobby != true {
                            Text(LobbyCopy.blindLobbyPrompt)
                                .font(.footnote)
                                .foregroundStyle(HuntColor.muted)
                                .accessibilityIdentifier("lobby-blind-lobby-prompt")
                        }
                        if store.isHost {
                            Toggle(
                                "Blind Lobby",
                                isOn: Binding(
                                    get: { store.match?.snapshot.blindLobby == true },
                                    set: { enabled in
                                        if enabled {
                                            blindLobbyEnablePulse += 1
                                            pulseVignetteIntensify()
                                        } else {
                                            vignetteIntensify = false
                                        }
                                        Task { await store.setBlindLobby(enabled: enabled) }
                                    }
                                )
                            )
                            .disabled(store.lobbyPlayerCount > 1)
                            .tint(HuntColor.signal)
                            .accessibilityIdentifier("lobby-blind-lobby-toggle")
                            .sensoryFeedback(.selection, trigger: blindLobbyEnablePulse) { old, new in
                                new > old
                            }
                        } else if store.match?.snapshot.blindLobby == true {
                            Text(LobbyCopy.blindLobbyOnGuest)
                                .font(.footnote)
                                .foregroundStyle(HuntColor.muted)
                                .accessibilityIdentifier("lobby-blind-lobby-guest-note")
                        }
                    }
                }

                // Everyone sees the live play-area size. Only the host gets the edit buttons.
                if let radius = store.match?.snapshot.arena?.boundaryCircle?.radiusMeters {
                    Text("Play area: \(Int(radius.rounded())) m radius")
                        .font(.footnote)
                        .foregroundStyle(HuntColor.muted)
                        .accessibilityIdentifier("lobby-radius-summary")
                }

                if store.isHost {
                    HStack(spacing: HuntSpacing.xs) {
                        HuntButton(
                            title: "Edit rules",
                            systemImage: "slider.horizontal.3",
                            tint: HuntColor.paper,
                            haptic: .light
                        ) { editing = .rules }
                            .accessibilityIdentifier("lobby-edit-rules")
                        // A polygon arena has no radius to edit, and the server would replace it.
                        if store.match?.snapshot.arena?.boundaryCircle != nil {
                        HuntButton(
                            title: "Edit map",
                            systemImage: "map",
                            tint: HuntColor.paper,
                            haptic: .light
                        ) { editing = .map }
                            .accessibilityIdentifier("lobby-edit-map")
                        }
                    }
                }

                VStack(spacing: HuntSpacing.sm) {
                    ForEach(Array(store.players.enumerated()), id: \.element.id) { index, player in
                        let redactAvatar = BlindLobbyChrome.shouldRedactName(
                            blindLobby: blindLobbyOn,
                            isSelf: player.isYou,
                            revealName: false
                        )
                        HStack(spacing: HuntSpacing.xs) {
                            Button {
                                guard store.isHost else { return }
                                store.cycleRole(player.id)
                            } label: {
                                HStack(spacing: HuntSpacing.sm) {
                                    PlayerAvatar(
                                        name: redactAvatar ? LobbyCopy.redactedPlayer : player.name,
                                        playerID: player.id,
                                        size: 28
                                    )
                                    lobbyPlayerNameRow(player: player, blindLobbyOn: blindLobbyOn)
                                    Spacer()
                                    if Self.showsLobbyRolePill(
                                        player: player,
                                        incognito: TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod),
                                        showsRoleLabels: RoleChrome.showsRoleLabels(huntStructure: store.match?.snapshot.huntStructure)
                                    ) {
                                        RolePill(role: player.role)
                                    }
                                }
                                .padding(14)
                                .background(HuntColor.inkRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.huntPress(.light))
                            .accessibilityLabel(lobbyPlayerAccessibilityLabel(player: player, blindLobbyOn: blindLobbyOn))
                            .contextMenu {
                                if !player.isYou {
                                    if let url = store.reportMailURL(playerID: player.id, displayName: player.name) {
                                        Button("Report") { openURL(url) }
                                    }
                                    Button("Block", role: .destructive) {
                                        pendingBlock = PendingBlock(id: player.id, name: player.name)
                                    }
                                }
                            }

                            if store.isHost, !player.isYou, !player.isHost {
                                Button {
                                    store.removeLobbyPlayer(player.id)
                                } label: {
                                    Image(systemName: "person.badge.minus")
                                        .foregroundStyle(HuntColor.warning)
                                        .frame(width: 44, height: 44)
                                        .background(HuntColor.inkRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.huntPress(.warning))
                                .accessibilityLabel("Remove \(player.name)")
                            }
                        }
                        .huntStagger(index: index, reduceMotion: reduceMotion)
                    }
                }

                if let demo = store.match?.snapshot.demo, demo.controlsEnabled {
                    Card {
                        VStack(alignment: .leading, spacing: HuntSpacing.sm) {
                            HStack {
                                Text("DEMO LOBBY")
                                    .font(.caption.weight(.bold))
                                    .tracking(1.2)
                                    .foregroundStyle(HuntColor.signal)
                                Spacer()
                                if let seconds = store.match?.snapshot.lobbyStartsInS {
                                    Text(demo.lobbyHold ? "Held at \(seconds)s" : "Starts in \(seconds)s")
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(HuntColor.warning)
                                        .contentTransition(.numericText(countsDown: true))
                                        .animation(.snappy, value: seconds)
                                }
                            }

                            HStack(spacing: 8) {
                                HuntButton(title: "Start now", systemImage: "flag.checkered") {
                                    store.demoEndPhase()
                                }
                                .accessibilityIdentifier("demo-lobby-start")

                                HuntButton(
                                    title: demo.lobbyHold ? "Resume" : "Hold",
                                    systemImage: demo.lobbyHold ? "play.fill" : "pause.fill",
                                    tint: HuntColor.paper,
                                    haptic: .light
                                ) {
                                    store.demoToggleLobbyHold()
                                }
                                .accessibilityIdentifier("demo-lobby-hold")
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("My team")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HuntColor.muted)
                                HStack(spacing: 8) {
                                    ForEach([PlayerRole.hider, .seeker], id: \.self) { role in
                                        let selected = store.match?.snapshot.you.role == role
                                        Button {
                                            store.demoSwitchTeam(role)
                                        } label: {
                                            Text(role == .hider ? "Hider" : "Seeker")
                                                .font(.subheadline.weight(.semibold))
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 36)
                                                .background(
                                                    selected ? (role == .hider ? HuntColor.hider : HuntColor.seeker) : HuntColor.ink,
                                                    in: Capsule()
                                                )
                                                .foregroundStyle(selected ? HuntColor.ink : HuntColor.paper)
                                                .animation(.snappy, value: selected)
                                        }
                                        .buttonStyle(.huntPress(.selection))
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Head start lock")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(HuntColor.muted)
                                HStack(spacing: 8) {
                                    ForEach(
                                        store.match?.snapshot.joinCode == "MERC42"
                                            ? ["locked_map"]
                                            : ["spawn_zone", "locked_map"],
                                        id: \.self
                                    ) { mode in
                                        let selected = demo.seekerLock == mode
                                        Button {
                                            store.demoSetSeekerLock(mode)
                                        } label: {
                                            Text(mode == "spawn_zone" ? "Spawn zone" : "Locked map")
                                                .font(.subheadline.weight(.semibold))
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 36)
                                                .background(
                                                    selected ? HuntColor.signal : HuntColor.ink,
                                                    in: Capsule()
                                                )
                                                .foregroundStyle(selected ? HuntColor.ink : HuntColor.paper)
                                                .animation(.snappy, value: selected)
                                        }
                                        .buttonStyle(.huntPress(.selection))
                                    }
                                }
                            }
                        }
                    }
                } else if let seconds = store.match?.snapshot.lobbyStartsInS {
                    Text("Sample hunt starts in \(seconds)s. Roles are already set. End the game to open results.")
                        .font(.footnote)
                        .foregroundStyle(HuntColor.warning)
                }

                if let note = store.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(HuntColor.warning)
                        .accessibilityIdentifier("lobby-note")
                }

                if store.isHost {
                    Stepper(value: $store.seekerCount, in: 1...max(1, store.players.count - 1)) {
                        Text("Seekers \(store.seekerCount)")
                            .foregroundStyle(HuntColor.paper)
                    }
                    .padding(.horizontal, 4)

                    HuntButton(
                        title: "Randomize roles",
                        systemImage: "shuffle",
                        tint: HuntColor.paper,
                        haptic: .light,
                        action: store.randomizeRoles
                    )
                    HuntButton(title: "Start hunt", systemImage: "flag.checkered", action: store.startLive)
                        .accessibilityIdentifier("start-hunt")
                    Text(
                        TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod)
                            ? LobbyCopy.incognitoRandomizeHint
                            : "Tap a player to cycle Hider and Seeker. Randomize uses the seeker count above. Everyone else hides."
                    )
                        .font(.footnote)
                        .foregroundStyle(HuntColor.muted)
                }
            }
            .padding(HuntSpacing.md)
            .padding(HuntSpacing.xxs)
            }
        }
        .background(HuntColor.ink)
        .overlay(alignment: .top) {
            if let notice = store.rolesShuffleNotice {
                RolesShuffleBanner(notice: notice)
                    .padding(.horizontal, HuntSpacing.md)
                    .padding(.top, HuntSpacing.xs)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .onTapGesture { store.clearRolesShuffleNotice() }
            }
        }
        .animation(reduceMotion ? nil : HuntMotion.sheet, value: store.rolesShuffleNotice?.seq)
        .sensoryFeedback(.success, trigger: store.rolesShuffleNotice?.seq) { _, new in new != nil }
        .animation(HuntMotion.sheet, value: editing?.id)
        .sheet(item: $editing) { kind in
            LobbyEditSheet(
                kind: kind,
                timers: store.match?.snapshot.timers,
                radiusM: store.match?.snapshot.arena?.boundaryCircle?.radiusMeters,
                incognitoLobby: TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod),
                hostOverrides: store.hostLobbyOverrides,
                mapModeFromServer: store.match?.snapshot.mapMode
            ) { editing = nil }
                .presentationDetents([.medium])
                .huntSolidSheet()
        }
        .alert("Leave this hunt?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive, action: store.goHome)
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Block this player?",
            isPresented: Binding(
                get: { pendingBlock != nil },
                set: { if !$0 { pendingBlock = nil } }
            )
        ) {
            Button("Block", role: .destructive) {
                if let pendingBlock {
                    store.blockPlayer(pendingBlock.id, displayName: pendingBlock.name)
                }
                pendingBlock = nil
            }
            Button("Cancel", role: .cancel) { pendingBlock = nil }
        } message: {
            Text("Their pin stays on the map as “Blocked Player #…”. You can unblock them in Account.")
        }
    }

    private var lobbySubtitle: String {
        let incognito = TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod)
        if incognito {
            return store.isHost ? LobbyCopy.incognitoHostSubtitle : LobbyCopy.incognitoGuestSubtitle
        }
        return store.isHost
            ? "Share the code, then set roles."
            : "Waiting for the host to start."
    }

    private static func showsLobbyRolePill(
        player: VisualPlayer,
        incognito: Bool,
        showsRoleLabels: Bool
    ) -> Bool {
        if !showsRoleLabels { return false }
        if !incognito { return true }
        if player.isYou { return true }
        return player.role != .unassigned
    }

    private static func showBlindLobbyControls(store: AppStore) -> Bool {
        TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod)
    }

    private func hostingSubtitle(blindLobbyOn: Bool) -> String {
        if store.isHost {
            return "You are hosting"
        }
        if blindLobbyOn {
            return LobbyCopy.blindLobbyHostHosting
        }
        return "\(store.hostName) is hosting"
    }

    private func pulseVignetteIntensify() {
        guard HuntMotion.allowsTravel(reduceMotion: reduceMotion) else { return }
        vignetteIntensify = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.55))
            vignetteIntensify = false
        }
    }

    @ViewBuilder
    private func lobbyPlayerNameRow(player: VisualPlayer, blindLobbyOn: Bool) -> some View {
        let redact = BlindLobbyChrome.shouldRedactName(
            blindLobby: blindLobbyOn,
            isSelf: player.isYou,
            revealName: false
        )
        HStack(spacing: 6) {
            if redact {
                RedactedNameMark()
            } else if player.isYou {
                Text("You")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(HuntColor.paper)
            } else {
                Text(displayNameForRoster(player.name, redacted: false))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(HuntColor.paper)
            }
            if player.isHost {
                Image(systemName: "crown.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HuntColor.signal)
                    .accessibilityLabel("Host")
            }
        }
    }

    /// Shows tape on blank server placeholders while Blind Lobby is on.
    private func displayNameForRoster(_ name: String, redacted: Bool) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if redacted || trimmed.isEmpty {
            return LobbyCopy.redactedPlayer
        }
        return name
    }

    private func lobbyPlayerAccessibilityLabel(player: VisualPlayer, blindLobbyOn: Bool) -> String {
        let redact = BlindLobbyChrome.shouldRedactName(
            blindLobby: blindLobbyOn,
            isSelf: player.isYou,
            revealName: false
        )
        let name: String
        if redact {
            name = LobbyCopy.redactedPlayer
        } else if player.isYou {
            name = "You"
        } else {
            name = displayNameForRoster(player.name, redacted: false)
        }
        return "\(name), \(player.role.rawValue)"
    }

}

private struct LobbyFloorPicker: View {
    var floors: [ArenaFloor]
    @Binding var selection: String?
    var onPick: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Your floor")
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(HuntColor.muted)
            Picker("Your floor", selection: pickerBinding) {
                ForEach(floors) { floor in
                    Text(floor.name).tag(floor.id)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("lobby-floor-picker")
        }
    }

    private var pickerBinding: Binding<String> {
        Binding(
            get: { selection ?? floors.first?.id ?? "" },
            set: { onPick($0) }
        )
    }
}

/// Invite URL under the lobby QR: readable capsule plus copy and share with quick press feedback.
private struct LobbyInviteLinkRow: View {
    let url: URL
    var onNote: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copyPulse = 0
    @State private var sharePulse = 0
    @State private var copyConfirmed = false
    @State private var shareConfirmed = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(url.absoluteString)
                .font(.caption.monospaced())
                .foregroundStyle(HuntColor.paper.opacity(0.94))
                .lineLimit(2)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    Capsule(style: .continuous)
                        .fill(HuntColor.paper.opacity(0.14))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(HuntColor.paper.opacity(0.12), lineWidth: 1)
                        )
                )
                .textSelection(.enabled)

            inviteActionButton(
                systemName: copyConfirmed ? "checkmark" : "doc.on.doc.fill",
                label: "Copy invite link",
                pulse: copyPulse,
                accessibilityIdentifier: "lobby-invite-copy"
            ) {
                UIPasteboard.general.string = url.absoluteString
                onNote("Invite link copied.")
                confirmCopy()
            }

            ShareLink(
                item: url,
                subject: Text("Join my hunt"),
                message: Text("Open this link to join my hunt.")
            ) {
                inviteActionLabel(
                    systemName: shareConfirmed ? "checkmark" : "square.and.arrow.up",
                    pulse: sharePulse
                )
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { confirmShare() })
            .accessibilityLabel("Share invite link")
            .accessibilityIdentifier("lobby-invite-share")
        }
        .sensoryFeedback(.success, trigger: copyPulse)
    }

    private func inviteActionButton(
        systemName: String,
        label: String,
        pulse: Int,
        accessibilityIdentifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            inviteActionLabel(systemName: systemName, pulse: pulse)
        }
        .buttonStyle(.huntPress(.light))
        .accessibilityLabel(label)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    private func inviteActionLabel(systemName: String, pulse: Int) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 40, height: 40)
            .background(HuntColor.paper.opacity(0.12), in: Circle())
            .overlay(Circle().strokeBorder(HuntColor.paper.opacity(0.14), lineWidth: 1))
            .foregroundStyle(HuntColor.paper)
            .scaleEffect(pulseScale(for: pulse))
            .animation(reduceMotion ? nil : HuntMotion.press, value: pulse)
    }

    private func pulseScale(for pulse: Int) -> CGFloat {
        guard !reduceMotion, pulse > 0 else { return 1 }
        return 0.94
    }

    private func confirmCopy() {
        copyConfirmed = true
        if reduceMotion {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                copyConfirmed = false
            }
            return
        }
        copyPulse += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            copyPulse += 1
            try? await Task.sleep(for: .milliseconds(820))
            copyConfirmed = false
        }
    }

    private func confirmShare() {
        shareConfirmed = true
        if reduceMotion {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                shareConfirmed = false
            }
            return
        }
        sharePulse += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            sharePulse += 1
            try? await Task.sleep(for: .milliseconds(820))
            shareConfirmed = false
        }
    }
}

/// Solid, full-width lobby banner so a reshuffle is hard to miss. Same look for host and players.
private struct RolesShuffleBanner: View {
    let notice: RolesShuffleNotice

    var body: some View {
        HStack(spacing: HuntSpacing.sm) {
            Image(systemName: "shuffle")
                .font(.title3.weight(.bold))
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title.uppercased())
                    .font(.subheadline.weight(.heavy))
                    .tracking(1.2)
                if let detail = notice.detail {
                    Text(detail)
                        .font(.subheadline.weight(.semibold))
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(HuntColor.ink)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HuntColor.signal, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("lobby-roles-shuffled")
    }
}
