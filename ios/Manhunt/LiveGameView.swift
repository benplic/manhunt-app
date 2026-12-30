import SwiftUI

struct LiveGameView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var showCode = false
    @State private var showHost = false
    @State private var showScanner = false
    @State private var showBoard = false
    @State private var showLog = false
    @State private var showDemo = false
    @State private var showForceTagPicker = false
    @State private var confirmLeave = false

    var body: some View {
        @Bindable var store = store
        let youAreHider = store.viewingRole == .hider
        let snapshot = store.match?.snapshot
        let chrome = HeadStartChrome.kind(
            phase: snapshot?.phase ?? .active,
            role: snapshot?.you.role ?? .unassigned,
            seekerLock: snapshot?.seekerLock
        )
        let spawnZones = snapshot?.spawnLock?.zones.map { $0.asVisual() } ?? []
        let emphasizeSpawn = chrome == .spawnZone
        let zones = LiveMapZones.visible(
            liveZones: store.liveZones,
            spawnZones: spawnZones,
            phase: snapshot?.phase ?? .active,
            emphasizeSpawn: emphasizeSpawn
        )
        let lockdownActive = snapshot?.you.effects?.contains("lockdown") == true
        return ZStack(alignment: .top) {
            HuntMap(
                boundary: store.mapArena.boundary,
                boundaryCircle: store.mapArena.boundaryCircle,
                zones: zones,
                reveals: store.liveReveals,
                footprintTrail: (store.match?.snapshot.you.footprints?.points ?? []).map {
                    VisualPoint(latitude: $0.lat, longitude: $0.lon)
                },
                people: store.livePeople,
                showHiders: true,
                // Hiders: radar effect shows seekers; server-sent OOB seeker pins
                // still draw without inventing pins from a local toggle.
                showSeekers: youAreHider ? store.shouldShowSeekerPins : true,
                fuzzyHiders: false,
                region: store.mapArena.region,
                onDrop: store.decoyPicking
                    ? { store.dropDecoy(at: $0) }
                    : (store.demoPicking ? { store.dropDemoMove(at: $0) } : nil),
                emphasizeSpawn: emphasizeSpawn,
                glidePeople: true,
                zoneShrink: store.zoneShrinkClock,
                scopeAim: store.scopeAimOverlay,
                lockdownActive: lockdownActive,
                pingIntervalS: FixFreshness.pingInterval(timers: snapshot?.timers),
                floors: store.mapArena.floors,
                defaultFloorId: store.mapArena.defaultFloorId,
                overlayBaseURL: URL(string: store.serverURL),
                reportedFloorId: Binding(
                    get: { store.reportedFloorId },
                    set: { store.setReportedFloorId($0) }
                )
            )
            // No `.ignoresSafeArea()` here. MapKit already draws edge to edge, and it
            // places the Apple Maps logo and Legal link inside the safe area. Ignoring
            // it pinned them in the screen corner. Apple's license forbids obscuring them.

            if chrome == .fullMap {
                HuntColor.ink.opacity(0.55).ignoresSafeArea()
                VStack(spacing: 8) {
                    Text("MAP LOCKED")
                        .font(.caption.weight(.bold))
                        .tracking(1.4)
                    Text("Seekers wait here.")
                        .font(HuntFont.title(28))
                }
                .foregroundStyle(HuntColor.paper)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            VStack(spacing: 10) {
                topBar
                if !store.isDemoGame && (store.locationAccuracy == .denied || store.locationAccuracy == .reduced) {
                    locationBlock
                }
                // Safety banners ("went dark") are one-at-a-time alerts now. The rest are state.
                if HeadStartChrome.showsFloatingNotice(chrome),
                   let banner = store.match?.snapshot.banners.last(where: { $0.tone != "safety" }) {
                    self.banner(title: banner.title, detail: banner.detail, tint: tone(banner.tone))
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
                if store.situation == .reconnecting {
                    banner(title: "Reconnecting", detail: "The last event will catch up when the socket returns.", tint: HuntColor.paper)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
                if store.situation == .outOfBounds {
                    let remaining = store.match?.snapshot.you.bounds.remainingS
                    banner(
                        title: remaining.map { "Out of bounds · \(clock($0))" } ?? "Out of bounds",
                        detail: "Get back inside the yellow line before the penalty.",
                        tint: HuntColor.warning
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
                if store.situation == .wrongFloor {
                    let remaining = store.match?.snapshot.you.floor.remainingS
                    banner(
                        title: remaining.map { "Wrong floor · \(clock($0))" } ?? "Wrong floor",
                        detail: "Pick the floor you are on before the penalty.",
                        tint: HuntColor.warning
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
                if store.decoyPicking {
                    // Hide the dock while picking so HuntMap's Drop point stays tappable.
                    HStack(spacing: 10) {
                        Text(store.note ?? "Drop a decoy inside the yellow line.")
                            .font(.footnote.weight(.semibold))
                        Spacer()
                        Button("Cancel") { store.cancelDecoyPick() }
                            .font(.footnote.weight(.semibold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.72), in: Capsule())
                    .foregroundStyle(HuntColor.paper)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if store.demoPicking {
                    HStack(spacing: 10) {
                        Text(store.note ?? "Pan the map, then drop where you want to walk.")
                            .font(.footnote.weight(.semibold))
                        Spacer()
                        Button("Cancel") { store.cancelDemoMovePick() }
                            .font(.footnote.weight(.semibold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.72), in: Capsule())
                    .foregroundStyle(HuntColor.paper)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if HeadStartChrome.showsFloatingNotice(chrome),
                          let alert = store.alerts.current,
                          alert.kind == .update {
                    // One alert at a time. `showID` makes a resumed alert appear (and be
                    // announced) again. The ping flash draws itself via PingFlashOverlay.
                    LiveUpdatePill(triggerKey: "\(store.alerts.showID)", text: alert.text, tone: alert.tone)
                        .id(store.alerts.showID)
                        .allowsHitTesting(false)
                } else if HeadStartChrome.showsFloatingNotice(chrome),
                          store.match?.snapshot.banners.isEmpty != false,
                          store.situation != .reconnecting,
                          store.situation != .outOfBounds,
                          store.situation != .wrongFloor,
                          !store.paused,
                          let note = store.note {
                    LiveUpdatePill(triggerKey: "note:\(note)", text: note, tone: "info")
                        .allowsHitTesting(false)
                }
                Spacer()
                    .allowsHitTesting(false)
                if !store.decoyPicking && !store.demoPicking {
                    LiveControls(
                        flashlightOn: store.flashlightOn,
                        onToggleFlashlight: store.toggleFlashlight
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            // Leaves the row above the dock free for the Maps logo and Legal link.
            .padding(.bottom, HuntMap.attributionClearance)
            .animation(.snappy, value: store.situation)
            .animation(.snappy, value: store.decoyPicking || store.demoPicking)
        }
        .safeAreaInset(edge: .bottom) {
            // Banners stay in the top column. The dock is pinned so a safety
            // alert cannot push Taunt off the screen.
            if !store.decoyPicking && !store.demoPicking {
                dock(youAreHider: youAreHider)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.decoyPicking || store.demoPicking)
        .sheet(isPresented: $showCode) {
            TagCodeSheet(token: store.match?.qrToken)
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showScanner) {
            TagScanSheet(code: $store.pasteToken) { token in
                store.submitQR(token)
                showScanner = false
            }
        }
        .sheet(isPresented: $showBoard) {
            LeaderboardSheet {
                showBoard = false
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showLog) {
            EventLogSheet(events: store.timeline) { showLog = false }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showDemo) {
            DemoPanelView { showDemo = false }
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog("Host", isPresented: $showHost, titleVisibility: .visible) {
            Button(store.paused ? "Resume" : "Pause", action: store.pauseOrResume)
            Button("Undo last tag", action: store.undoLastTag)
            if store.isDemoGame {
                Button("Force tag…") { showForceTagPicker = true }
            }
            Button("End game", role: .destructive, action: store.endLive)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Force tag whom?", isPresented: $showForceTagPicker, titleVisibility: .visible) {
            ForEach(store.demoForceTagCandidates) { player in
                Button(player.displayName) {
                    store.demoForceTag(hiderID: player.playerId)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Leave this hunt?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive, action: store.goHome)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Rescue whom?",
            isPresented: $store.showRescuePicker,
            titleVisibility: .visible
        ) {
            ForEach(store.rescueablePlayers) { player in
                Button(player.displayName) {
                    store.confirmRescue(playerID: player.playerId.uuidString)
                }
            }
            Button("Cancel", role: .cancel, action: store.cancelRescuePicker)
        }
        .confirmationDialog(
            "Move which safe zone?",
            isPresented: $store.showMoveSafePicker,
            titleVisibility: .visible
        ) {
            ForEach(store.movableSafeZones) { zone in
                Button(zone.name.isEmpty ? "Safe zone" : zone.name) {
                    store.beginMoveSafe(zoneID: zone.id)
                }
            }
            Button("Cancel", role: .cancel, action: store.cancelMoveSafePicker)
        }
        .onChange(of: store.situation) { _, situation in
            if situation == .outOfBounds || situation == .wrongFloor {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
        // The alert clock only runs while its surface can be seen (not during a map pick or
        // the full-map head-start lock), so no alert is used up unseen.
        .onChange(of: alertSurfaceVisible(chrome)) { _, visible in
            store.alerts.setSuspended(!visible)
        }
        .onAppear {
            store.alerts.setSuspended(!alertSurfaceVisible(chrome))
        }
        // An overlay, not a sibling after `return`: a statement after `return` never runs
        // (the compiler warns "code after 'return' will never be executed"), so the ping
        // flash and its haptic were never mounted. `AlertPresenter.onShow` sets the pulse.
        .overlay { PingFlashOverlay(pulse: store.pingPulse) }
        // Notes are one-line messages. Without this expiry a note stayed on the pill and came
        // back after every alert, which read as a duplicate.
        .task(id: store.note) {
            guard store.note != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            store.note = nil
        }
    }

    private func alertSurfaceVisible(_ chrome: HeadStartChrome.Kind) -> Bool {
        AlertSurface.isVisible(
            floatingNoticeShown: HeadStartChrome.showsFloatingNotice(chrome),
            mapPicking: store.decoyPicking || store.demoPicking,
            coveredByModal: showScanner || confirmLeave || store.showSafetyModal
        )
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                mapIconChip(systemName: "house.fill", label: "Home") { confirmLeave = true }
                mapIconChip(systemName: "trophy.fill", label: "Leaderboard") { showBoard = true }
                mapIconChip(systemName: "book.closed.fill", label: "Event log") {
                    showLog = true
                    Task { await store.loadTimeline() }
                }
                if RoleChrome.showsRoleLabels(huntStructure: store.match?.snapshot.huntStructure) {
                    RolePill(role: store.viewingRole)
                }
                Spacer(minLength: 0)
                SignalBarsView(health: { store.socketHealth() }, onTap: { store.explainConnection() })
                if store.demoControlsEnabled {
                    mapChip("Demo") { showDemo = true }
                        .accessibilityIdentifier("demo-controls-chip")
                } else if store.isDemoGame {
                    mapChip("Walk") { store.beginDemoMovePick() }
                        .accessibilityIdentifier("demo-walk-chip")
                }
                if store.isHost {
                    Button {
                        showHost = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .buttonStyle(.huntPress(.light))
                    .accessibilityLabel("Host controls")
                }
            }
            LiveHUD(
                snapshot: store.match?.snapshot,
                paused: store.paused,
                anchoredAt: store.match?.clockAnchorAt ?? Date(),
                situation: store.situation
            )
        }
        .foregroundStyle(HuntColor.paper)
    }

    private func mapChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 8)
                .frame(height: 32)
                .background(.black.opacity(0.55), in: Capsule())
        }
        .buttonStyle(.huntPress(.light))
    }

    private func mapIconChip(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 36, height: 32)
                .background(.black.opacity(0.55), in: Capsule())
        }
        .buttonStyle(.huntPress(.light))
        .accessibilityLabel(label)
    }

    private var locationBlock: some View {
        banner(
            title: store.locationAccuracy == .denied ? "Location is off" : "Precise location is off",
            detail: "Allow precise location while you play. TagSprint never asks for Always.",
            tint: HuntColor.danger,
            actionTitle: "Open Settings",
            action: { AppSettings.open() }
        )
    }

    private func dock(youAreHider: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(store.shownPoints) pts")
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: store.shownPoints)
                    // No line when the warmth is hidden: the row collapses, no empty gap.
                    if let hintLine = HintCopy.line(
                        role: store.match?.snapshot.you.role ?? .unassigned,
                        hint: store.match?.snapshot.you.hint
                    ) {
                        Text(hintLine)
                            .font(.footnote)
                            .foregroundStyle(HuntColor.muted)
                    }
                }
                Spacer()
            }
            if store.match?.snapshot.you.status == .eliminated {
                waitingCard(title: "You're out", subtitle: "Wait for the hunt to end")
            } else {
                switch DockChrome.state(
                    phase: store.match?.snapshot.phase ?? .active,
                    role: store.viewingRole,
                    remainingS: store.match?.snapshot.phaseRemainingS,
                    spawnHolding: store.match?.snapshot.spawnLock?.holding == true,
                    seekerOutsideSpawn: store.match?.snapshot.spawnLock?.outside == true,
                    incognitoPulse: TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod)
                ) {
                case let .headStartWaiting(title, subtitle):
                    waitingCard(title: title, subtitle: subtitle)
                case .activeTagging:
                    if TagChrome.showsQRScan(tagMethod: store.match?.snapshot.tagMethod) {
                        scanTagButton
                    } else {
                        pulseTagButton
                    }
                    if let tagMessage = store.tagMessage {
                        Text(tagMessage)
                            .font(.caption)
                            .foregroundStyle(HuntColor.warning)
                    }
                case .activeHider:
                    if store.match?.snapshot.phase == .active,
                       store.match?.snapshot.you.tauntEnabled != false,
                       !TagChrome.usesPulseTagging(tagMethod: store.match?.snapshot.tagMethod)
                    {
                        let wait = store.match?.snapshot.you.tauntCooldownS ?? 0
                        Button(action: store.taunt) {
                            Label {
                                Text(wait > 0 ? "Taunt · \(wait)s" : "Taunt")
                                    .contentTransition(.numericText(countsDown: true))
                            } icon: {
                                Image(systemName: "megaphone.fill")
                            }
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 48)
                                .background(HuntColor.warning, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(HuntColor.ink)
                        }
                        .buttonStyle(.huntPress(.medium))
                        .disabled(wait > 0)
                        .accessibilityIdentifier("taunt")
                    }
                    if TagChrome.showsHiderTagCode(tagMethod: store.match?.snapshot.tagMethod) {
                        Button {
                            showCode = true
                        } label: {
                            Label("Show tag code", systemImage: "qrcode")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 48)
                                .background(HuntColor.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(HuntColor.ink)
                        }
                        .buttonStyle(.huntPress(.light))
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.dockPowerChips()) { chip in
                        let request = store.purchaseRequest(for: chip)
                        let enabled = request.map(PowerUpRules.chipIsTappable) ?? false
                        let explainDenied = request.map(PowerUpRules.chipShowsDenialOnTap) ?? false
                        let cooling = store.match?.snapshot.you.cooldowns?[chip.id] ?? 0
                        Button {
                            store.buyPower(chip)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Image(systemName: chip.systemImage)
                                    Text(chip.title)
                                        .font(.subheadline.weight(.semibold))
                                }
                                Text(cooling > 0 ? "\(cooling)s" : "\(chip.cost) pts")
                                    .font(.caption2)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                enabled ? HuntColor.ink : HuntColor.ink.opacity(0.35),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .foregroundStyle(enabled ? HuntColor.paper : HuntColor.paper.opacity(0.45))
                            .animation(.easeOut(duration: 0.2), value: enabled)
                        }
                        .buttonStyle(.huntPress(.medium))
                        .disabled(!enabled && !explainDenied)
                        .accessibilityLabel(chip.title)
                    }
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .colorScheme(.dark)
    }

    private func waitingCard(title: String, subtitle: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.headline.weight(.bold))
                .foregroundStyle(HuntColor.paper)
            Text(subtitle)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(HuntColor.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .background(HuntColor.ink.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(HuntColor.line, lineWidth: 1)
        )
        .accessibilityIdentifier("head-start-waiting")
    }

    private var scanTagButton: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                showScanner = true
            } label: {
                Text(TagChrome.seekerTagLabel(tagMethod: store.match?.snapshot.tagMethod))
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .background(HuntColor.seeker, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(HuntColor.paper)
            }
            .buttonStyle(.huntPress(.medium))
            .accessibilityIdentifier("tag")
            Text(TagChrome.seekerTagHelp(tagMethod: store.match?.snapshot.tagMethod))
                .font(.caption2)
                .foregroundStyle(HuntColor.muted)
        }
    }

    private var pulseTagButton: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                store.pulseTag()
            } label: {
                Text(TagChrome.seekerTagLabel(tagMethod: store.match?.snapshot.tagMethod))
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(alignment: .leading) {
                        GeometryReader { geo in
                            if store.scopePulseHoldProgress > 0 {
                                Rectangle()
                                    .fill(HuntColor.paper.opacity(0.35))
                                    .frame(width: geo.size.width * store.scopePulseHoldProgress)
                            }
                        }
                    }
                    .background(HuntColor.seeker)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(HuntColor.paper)
            }
            .buttonStyle(.huntPress(.medium))
            .accessibilityIdentifier("tag")
            .simultaneousGesture(scopePulseHoldGesture)
            Text(pulseTagHelp)
                .font(.caption2)
                .foregroundStyle(HuntColor.muted)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                store.cancelScopePulseHold()
            }
        }
    }

    private var pulseTagHelp: String {
        if store.scopeEffectActive {
            return "Hold Pulse about a second for extended range."
        }
        return TagChrome.seekerTagHelp(tagMethod: store.match?.snapshot.tagMethod)
    }

    private var scopePulseHoldGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard store.scopeEffectActive else { return }
                store.beginScopePulseHold()
            }
            .onEnded { _ in
                store.cancelScopePulseHold()
            }
    }

    private func banner(
        title: String,
        detail: String,
        tint: Color,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(tint).frame(width: 8, height: 8).padding(.top, 6)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.bold))
                    Text(detail).font(.caption).foregroundStyle(HuntColor.paper.opacity(0.85))
                }
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.huntPress(.light))
                        .accessibilityIdentifier("open-settings")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HuntColor.ink.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .foregroundStyle(HuntColor.paper)
        .transition(.move(edge: .top).combined(with: .opacity))
        .allowsHitTesting(action != nil)
    }

    private func tone(_ raw: String) -> Color {
        switch raw {
        case "warning": return HuntColor.warning
        case "safety", "danger": return HuntColor.danger
        case "success": return HuntColor.signal
        default: return HuntColor.paper
        }
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

}

private struct LeaderboardSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    var dismiss: () -> Void
    @State private var pendingBlock: PendingBlock?

    var body: some View {
        NavigationStack {
            // Bars age in real time. Re-read the clock every few seconds, not on every frame.
            TimelineView(.periodic(from: .now, by: 5)) { timeline in
                content(now: timeline.date)
            }
            .navigationTitle("Leaderboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismiss)
                }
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
    }
    @ViewBuilder
    private func content(now: Date) -> some View {
        let snapshot = store.match?.snapshot
        let sections = RosterGrouping.group(snapshot?.players ?? [])
        // Display names go through the block list, so a blocked player stays masked here.
        let names = Dictionary(store.players.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        List {
            if sections.isEmpty {
                Text("No scores yet.")
                    .foregroundStyle(HuntColor.muted)
            }
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.rows) { row in
                        rosterRow(row, names: names, snapshot: snapshot, now: now)
                    }
                }
            }
        }
    }

    private func rosterRow(
        _ row: RosterGrouping.Row,
        names: [String: String],
        snapshot: PlayerViewDTO?,
        now: Date
    ) -> some View {
        let player = row.player
        let id = player.playerId.uuidString
        let name = names[id] ?? player.displayName
        let isYou = player.playerId == snapshot?.you.playerId
        let reading = snapshot.flatMap { view in
            FixFreshness.reading(
                location: player.location,
                status: player.status,
                expectsFix: FixFreshness.viewerExpectsFix(
                    viewerID: view.you.playerId,
                    viewerRole: view.you.role,
                    viewerStatus: view.you.status,
                    playerID: player.playerId,
                    playerRole: player.role,
                    phase: view.phase
                ),
                pingIntervalS: FixFreshness.pingInterval(timers: view.timers),
                now: now
            )
        }
        return HStack {
            Text("\(row.rank)")
                .font(.headline.monospacedDigit())
                .frame(width: 24, alignment: .leading)
                .foregroundStyle(HuntColor.signal)
            PlayerAvatar(name: name, playerID: id, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(isYou ? "\(name) (you)" : name)
                    if player.isHost {
                        Image(systemName: "crown.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(HuntColor.signal)
                            .accessibilityLabel("Host")
                    }
                    if row.tagged {
                        Text("Tagged")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .overlay(Capsule().stroke(HuntColor.signal, lineWidth: 1))
                            .foregroundStyle(HuntColor.signal)
                    }
                }
                if let note = RosterGrouping.statusNote(player.status) {
                    Text(note)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HuntColor.muted)
                }
            }
            Spacer()
            if let reading {
                FixBarsView(reading: reading)
            }
            Text("\(row.points)")
                .font(.headline.monospacedDigit())
        }
        .contextMenu {
            if !isYou {
                if let url = store.reportMailURL(playerID: id, displayName: name) {
                    Button("Report") { openURL(url) }
                }
                Button("Block", role: .destructive) {
                    pendingBlock = PendingBlock(id: id, name: name)
                }
            }
        }
    }
}
private struct EventLogSheet: View {
    var events: [TimelineEventDTO]
    var dismiss: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if events.isEmpty {
                    Text("Nothing has happened yet.")
                        .foregroundStyle(HuntColor.muted)
                }
                ForEach(TimelineOrder.sorted(events)) { event in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.type.replacingOccurrences(of: "_", with: " "))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HuntColor.muted)
                        Text(event.payload.text ?? event.type)
                    }
                }
            }
            .navigationTitle("Event log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: dismiss)
                }
            }
        }
    }
}

private struct TagCodeSheet: View {
    var token: String?

    var body: some View {
        VStack(spacing: 16) {
            Text("Tag code")
                .font(HuntFont.title(28))
            if let token {
                QRCodeView(token: token)
                    .frame(width: 220, height: 220)
                Text("This code rotates about every 30 seconds. A seeker on the app or the website can scan it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("Waiting for a tag code from the server.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
    }
}
