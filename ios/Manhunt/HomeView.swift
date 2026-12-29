import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scanningInvite = false
    @State private var renamingArenaID: UUID?
    @State private var renameArenaDraft = ""
    @State private var deletingArenaID: UUID?
    @State private var confirmSignOut = false
    @State private var showAccount = false

    var body: some View {
        @Bindable var store = store
        return ScrollView {
            VStack(alignment: .leading, spacing: HuntSpacing.lg) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: HuntSpacing.xxs) {
                        Text(store.displayName)
                            .font(HuntFont.title(36))
                            .foregroundStyle(HuntColor.paper)
                    }
                    Spacer()
                    Button("Account") { showAccount = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HuntColor.signal)
                        .accessibilityIdentifier("open-account")
                    Button("Sign out") { confirmSignOut = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HuntColor.muted)
                }

                // An opened invite link puts the filled join card first.
                if store.showsPendingInvite { joinCard }

                // Mode select is the first action after sign-in (Short-term / Long-term).
                homePlaySection

                if !store.showsPendingInvite { joinCard }

                if let note = store.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(HuntColor.signal)
                }

                sectionTitle("Arenas")
                ForEach(store.arenas) { arena in
                    Card {
                        HStack {
                            Button {
                                store.editArena(arena.id.uuidString)
                            } label: {
                                VStack(alignment: .leading, spacing: HuntSpacing.xxs) {
                                    Text(arena.name)
                                        .font(.headline)
                                        .foregroundStyle(HuntColor.paper)
                                    Text("\(arena.zones.count) zones")
                                        .font(.subheadline)
                                        .foregroundStyle(HuntColor.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.huntPress(.light))
                            Button("Rename") {
                                renameArenaDraft = arena.name
                                renamingArenaID = arena.id
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HuntColor.signal)
                            Button("Delete") {
                                deletingArenaID = arena.id
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HuntColor.warning)
                        }
                    }
                }
                Button("New arena", action: store.beginNewArena)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HuntColor.signal)
                    .accessibilityIdentifier("new-arena")

                BuildNumberLabel(identifier: "home-build-number")
            }
            .padding(HuntSpacing.md)
            .padding(HuntSpacing.xxs)
        }
        .background(HuntColor.ink)
        .sheet(isPresented: $scanningInvite) {
            QRScannerView { payload in
                scanningInvite = false
                store.openInvite(payload)
            }
            .ignoresSafeArea()
            .huntSolidSheet()
        }
        .animation(HuntMotion.sheet, value: scanningInvite)
        .animation(HuntMotion.sheet, value: showAccount)
        .sheet(isPresented: $showAccount) {
            AccountView()
                .huntSolidSheet()
        }
        .alert("Rename arena", isPresented: Binding(
            get: { renamingArenaID != nil },
            set: { if !$0 { renamingArenaID = nil } }
        )) {
            TextField("Name", text: $renameArenaDraft)
            Button("Save") {
                if let id = renamingArenaID {
                    store.renameArena(id: id, to: renameArenaDraft)
                }
                renamingArenaID = nil
            }
            Button("Cancel", role: .cancel) { renamingArenaID = nil }
        }
        .alert("Delete this arena?", isPresented: Binding(
            get: { deletingArenaID != nil },
            set: { if !$0 { deletingArenaID = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let id = deletingArenaID {
                    store.deleteArena(id: id)
                }
                deletingArenaID = nil
            }
            Button("Cancel", role: .cancel) { deletingArenaID = nil }
        } message: {
            Text("Games already started keep their saved snapshot.")
        }
        .alert("Sign out?", isPresented: $confirmSignOut) {
            Button("Sign out", role: .destructive, action: store.signOut)
            Button("Cancel", role: .cancel) {}
        }
    }

        private var joinCard: some View {
        @Bindable var store = store
        return Card {
            VStack(alignment: .leading, spacing: HuntSpacing.sm) {
                Text(store.showsPendingInvite ? "Join with your invite" : "Or join with a code")
                    .font(.headline)
                    .foregroundStyle(HuntColor.paper)
                JoinCodeEntryField(text: $store.joinDraft)
                    .onChange(of: store.joinDraft) { _, newValue in
                        let cleaned = String(newValue.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(6))
                        if cleaned != newValue { store.joinDraft = cleaned }
                    }
                if let joinMessage = store.joinMessage {
                    Text(joinMessage)
                        .font(.footnote)
                        .foregroundStyle(HuntColor.warning)
                }
                HuntButton(title: "Join", tint: HuntColor.paper, action: store.join)
                    .accessibilityIdentifier("join-game")
                HuntButton(
                    title: "Scan invite QR",
                    systemImage: "qrcode.viewfinder",
                    tint: HuntColor.paper,
                    haptic: .light
                ) {
                    scanningInvite = true
                }
                .accessibilityIdentifier("scan-invite")
                Text("Try PARK42 to open the sample lobby.")
                    .font(.footnote)
                    .foregroundStyle(HuntColor.muted)
            }
        }
    }

@ViewBuilder
    private var homePlaySection: some View {
        VStack(alignment: .leading, spacing: HuntSpacing.sm) {
            Text(HomeCopy.chooseGameTitle)
                .font(HuntFont.title(28))
                .foregroundStyle(HuntColor.paper)
                .accessibilityIdentifier("home-choose-game")
            Text(HomeCopy.chooseGameBlurb)
                .font(.subheadline)
                .foregroundStyle(HuntColor.muted)
            playableModeCard(
                title: HomeCopy.classicTitle,
                blurb: HomeCopy.classicBlurb,
                identifier: "submode-classic",
                staggerIndex: 0,
                action: { store.beginCreate(submode: .classic) }
            )
            playableModeCard(
                title: HomeCopy.incognitoTitle,
                blurb: HomeCopy.incognitoBlurb,
                identifier: "submode-incognito",
                staggerIndex: 1,
                action: { store.beginCreate(submode: .incognito) }
            )
        }
    }

    private func playableModeCard(
        title: String,
        blurb: String,
        identifier: String,
        staggerIndex: Int,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            modeCardLabel(title: title, blurb: blurb)
        }
        .buttonStyle(.huntPress(.medium))
        .huntStagger(index: staggerIndex, reduceMotion: reduceMotion)
        .accessibilityIdentifier(identifier)
    }

    private func modeCardLabel(title: String, blurb: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: HuntSpacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(HuntColor.paper)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HuntColor.signal)
                }
                Text(blurb)
                    .font(.subheadline)
                    .foregroundStyle(HuntColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(HuntColor.muted)
    }
}