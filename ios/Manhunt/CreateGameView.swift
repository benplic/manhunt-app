import SwiftUI

struct CreateGameView: View {
    @Environment(AppStore.self) private var store
    @State private var renamingPresetID: String?
    @State private var renamePresetDraft = ""
    @State private var deletingPresetID: String?

    var body: some View {
        @Bindable var store = store
        let activePreset = RulePreset.matching(modules: store.modules)
        let isCircleArena = store.selectedArena?.boundaryCircle != nil
        let selectedSavedID = store.editingPresetID
        let isIncognitoCreate = store.createPresetID == "incognito"
        return ScrollView {
            VStack(alignment: .leading, spacing: HuntSpacing.md) {
                ScreenHeader(
                    title: store.createPresetID == "incognito" ? HomeCopy.incognitoTitle : "New game",
                    subtitle: store.createPresetID == "incognito"
                        ? "Dark map and pulse tagging defaults. Tweak rules before you open the lobby."
                        : "Pick a park and a ruleset.",
                    onBack: store.backFromCreate
                )

                Text("ARENA")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(HuntColor.muted)
                ForEach(store.arenas) { arena in
                    Button {
                        store.arenaID = arena.id.uuidString
                    } label: {
                        Card {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(arena.name)
                                            .font(.headline)
                                            .foregroundStyle(HuntColor.paper)
                                        if arena.boundaryCircle != nil {
                                            Text("Circle")
                                                .font(.caption2.weight(.bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(HuntColor.signal.opacity(0.2), in: Capsule())
                                                .foregroundStyle(HuntColor.signal)
                                        }
                                    }
                                    Text("\(arena.zones.count) zones")
                                        .font(.subheadline)
                                        .foregroundStyle(HuntColor.muted)
                                }
                                Spacer()
                                Image(systemName: store.arenaID == arena.id.uuidString ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(store.arenaID == arena.id.uuidString ? HuntColor.signal : HuntColor.muted)
                            }
                        }
                    }
                    .buttonStyle(.huntPress(.medium))
                }

                if !isIncognitoCreate {
                    HStack {
                        Text("HOUSE RULES")
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(HuntColor.muted)
                        Spacer()
                        if activePreset == nil {
                            Text("Custom")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HuntColor.signal)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: HuntSpacing.xs) {
                            ForEach(RulePreset.allCases) { preset in
                                let selected = activePreset == preset && selectedSavedID == nil
                                Button {
                                    store.editingPresetID = nil
                                    store.applyRulePreset(preset)
                                } label: {
                                    Text(preset.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(
                                            selected ? HuntColor.seeker : HuntColor.inkRaised,
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule().stroke(selected ? HuntColor.seeker : HuntColor.line, lineWidth: 1)
                                        )
                                        .foregroundStyle(HuntColor.paper)
                                }
                                .buttonStyle(.huntPress(.selection))
                                .accessibilityIdentifier("preset-\(preset.rawValue)")
                            }
                            ForEach(store.savedPresets) { preset in
                                let selected = selectedSavedID == preset.id
                                HStack(spacing: 6) {
                                    Button {
                                        store.applySavedPreset(preset)
                                    } label: {
                                        Text(preset.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)
                                    Button("Rename") {
                                        renamePresetDraft = preset.name
                                        renamingPresetID = preset.id
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(HuntColor.signal)
                                    Button("Delete") {
                                        deletingPresetID = preset.id
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(HuntColor.warning)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    selected ? HuntColor.seeker : HuntColor.inkRaised,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().stroke(selected ? HuntColor.seeker : HuntColor.line, lineWidth: 1)
                                )
                                .foregroundStyle(HuntColor.paper)
                                .accessibilityIdentifier("saved-preset-\(preset.id)")
                            }
                        }
                    }

                    Button("New preset", action: store.openNewPreset)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HuntColor.signal)
                        .accessibilityIdentifier("new-preset")

                    Text(activePreset?.blurb ?? "Custom: adjusted from base rules.")
                        .font(.footnote)
                        .foregroundStyle(HuntColor.muted)
                } else {
                    Text("PACK RULES")
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(HuntColor.muted)
                    incognitoPackCard
                }

                if let note = store.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(HuntColor.warning)
                        .accessibilityIdentifier("create-note")
                }

                Card {
                    VStack(alignment: .leading, spacing: HuntSpacing.sm) {
                        quickStepperRow(
                            title: "Round length",
                            moduleID: "win",
                            rowID: "time_limit",
                            valueText: { "\(Int($0.rounded())) min" }
                        )
                        if !isIncognitoCreate {
                            Divider().background(HuntColor.line)
                            quickStepperRow(
                                title: "Head start",
                                moduleID: "head_start",
                                rowID: "duration",
                                ensureEnabled: true,
                                valueText: { formatDuration(Int($0.rounded())) }
                            )
                            Divider().background(HuntColor.line)
                            quickStepperRow(
                                title: "Pings",
                                moduleID: "reveal_fuzzy",
                                rowID: "interval",
                                ensureEnabled: true,
                                valueText: { "Every \(formatDuration(Int($0.rounded())))" }
                            )
                            Divider().background(HuntColor.line)
                        }
                        zoneShrinkRow(isCircleArena: isCircleArena)
                        Divider().background(HuntColor.line)
                        Button("All rules", action: store.openCurrentRules)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HuntColor.signal)
                    }
                }

                HuntButton(title: "Open lobby", systemImage: "person.3", action: store.openLobbyAsHost)
                    .accessibilityIdentifier("open-lobby")
            }
            .padding(HuntSpacing.md)
            .padding(HuntSpacing.xxs)
        }
        .background(HuntColor.ink)
        .alert("Rename preset", isPresented: Binding(
            get: { renamingPresetID != nil },
            set: { if !$0 { renamingPresetID = nil } }
        )) {
            TextField("Name", text: $renamePresetDraft)
            Button("Save") {
                if let id = renamingPresetID {
                    store.renamePreset(id: id, to: renamePresetDraft)
                }
                renamingPresetID = nil
            }
            Button("Cancel", role: .cancel) { renamingPresetID = nil }
        }
        .alert("Delete this preset?", isPresented: Binding(
            get: { deletingPresetID != nil },
            set: { if !$0 { deletingPresetID = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let id = deletingPresetID {
                    store.deletePreset(id: id)
                }
                deletingPresetID = nil
            }
            Button("Cancel", role: .cancel) { deletingPresetID = nil }
        } message: {
            Text("This only removes the saved ruleset.")
        }
    }

    @ViewBuilder
    private func quickStepperRow(
        title: String,
        moduleID: String,
        rowID: String,
        ensureEnabled: Bool = false,
        valueText: @escaping (Double) -> String
    ) -> some View {
        if let mIdx = store.modules.firstIndex(where: { $0.id == moduleID }),
           let rIdx = store.modules[mIdx].rows.firstIndex(where: { $0.id == rowID }),
           case let .stepper(min, max, step, _, _) = store.modules[mIdx].rows[rIdx].control {
            let current = store.modules[mIdx].rows[rIdx].number
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(HuntColor.muted)
                    Text(valueText(current))
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(HuntColor.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .foregroundStyle(HuntColor.paper)
                        .monospacedDigit()
                }
                Spacer()
                HStack(spacing: 2) {
                    Button {
                        if ensureEnabled { store.modules[mIdx].enabled = true }
                        store.modules[mIdx].rows[rIdx].number = Swift.max(min, current - step)
                    } label: {
                        Image(systemName: "minus")
                            .frame(width: 40, height: 34)
                            .background(HuntColor.ink)
                            .foregroundStyle(HuntColor.paper)
                    }
                    .buttonStyle(.huntPress(.light))
                    .disabled(current <= min)
                    Button {
                        if ensureEnabled { store.modules[mIdx].enabled = true }
                        store.modules[mIdx].rows[rIdx].number = Swift.min(max, current + step)
                    } label: {
                        Image(systemName: "plus")
                            .frame(width: 40, height: 34)
                            .background(HuntColor.ink)
                            .foregroundStyle(HuntColor.paper)
                    }
                    .buttonStyle(.huntPress(.light))
                    .disabled(current >= max)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func zoneShrinkRow(isCircleArena: Bool) -> some View {
        if let mIdx = store.modules.firstIndex(where: { $0.id == "zone_shrink" }) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(
                    isOn: Binding(
                        get: { isCircleArena && store.modules[mIdx].enabled },
                        set: { store.modules[mIdx].enabled = $0 }
                    )
                ) {
                    Text("Zone shrinks")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCircleArena ? HuntColor.paper : HuntColor.muted)
                }
                .tint(HuntColor.signal)
                .disabled(!isCircleArena)
                .accessibilityIdentifier("zone-shrink-toggle")

                if !isCircleArena {
                    Text("Zone shrinking is only available for circle play areas.")
                        .font(.caption)
                        .foregroundStyle(HuntColor.muted)
                } else if store.modules[mIdx].enabled {
                    quickStepperRow(
                        title: "Shrink interval",
                        moduleID: "zone_shrink",
                        rowID: "every",
                        valueText: { "Every \(Int($0.rounded())) min" }
                    )
                }
            }
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) s" }
        if seconds % 60 == 0 { return "\(seconds / 60) min" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var incognitoPackCard: some View {
        Card {
            VStack(alignment: .leading, spacing: HuntSpacing.sm) {
                Text("Hunt structure")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HuntColor.paper)
                Picker(
                    "Hunt structure",
                    selection: Binding(
                        get: { IncognitoPackChrome.huntStructure(in: store.modules) },
                        set: { IncognitoPackChrome.setHuntStructure($0, modules: &store.modules) }
                    )
                ) {
                    ForEach(IncognitoPackChrome.huntStructureOptions, id: \.value) { option in
                        Text(option.label).tag(option.value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("create-hunt-structure")

                Text("Map mode")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HuntColor.paper)
                Picker(
                    "Map mode",
                    selection: Binding(
                        get: { IncognitoPackChrome.mapMode(in: store.modules) },
                        set: { IncognitoPackChrome.setMapMode($0, modules: &store.modules) }
                    )
                ) {
                    ForEach(IncognitoPackChrome.mapModeOptions, id: \.value) { option in
                        Text(option.label).tag(option.value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("create-map-mode")
            }
        }
    }
}
