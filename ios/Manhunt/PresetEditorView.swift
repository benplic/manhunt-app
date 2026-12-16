import SwiftUI

struct PresetEditorView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let packOnly = store.incognitoPackRulesEditorOnly
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(
                    title: store.presetManagementEnabled
                        ? (store.editingPresetID == nil ? "New preset" : "Edit preset")
                        : "Rules",
                    subtitle: packOnly
                        ? "Incognito pack modules and stealth kit."
                        : "Built from the server's module schema.",
                    onBack: store.closePreset
                )

                if store.presetManagementEnabled {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Preset name", text: $store.presetName)
                                .textInputAutocapitalization(.words)
                                .foregroundStyle(HuntColor.paper)
                                .padding(12)
                                .background(HuntColor.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            if let note = store.note {
                                Text(note)
                                    .font(.footnote)
                                    .foregroundStyle(HuntColor.warning)
                            }
                            HuntButton(
                                title: store.isSavingPreset
                                    ? "Saving…"
                                    : (store.editingPresetID == nil ? "Save preset" : "Save changes"),
                                action: { Task { await store.savePreset() } }
                            )
                            .disabled(store.isSavingPreset)
                            Button("New preset", action: store.beginNewPreset)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HuntColor.signal)
                                .buttonStyle(.huntPress(.light))
                            ForEach(store.savedPresets) { preset in
                                HStack {
                                    Button(preset.name) { store.loadPreset(preset) }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(HuntColor.signal)
                                        .buttonStyle(.huntPress(.light))
                                    Button("Rename") { store.loadPreset(preset) }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(HuntColor.muted)
                                        .buttonStyle(.huntPress(.light))
                                    Button("Delete") { store.deletePreset(id: preset.id) }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(HuntColor.warning)
                                        .buttonStyle(.huntPress(.warning))
                                }
                            }
                        }
                    }
                }

                ForEach($store.modules) { $module in
                    if IncognitoRulesEditor.showsModule(module.id, incognitoPackRulesOnly: packOnly) {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            if module.locked {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(module.title)
                                        .font(.headline)
                                        .foregroundStyle(HuntColor.paper)
                                    Text(module.blurb)
                                        .font(.footnote)
                                        .foregroundStyle(HuntColor.muted)
                                }
                                ForEach($module.rows) { $row in
                                    if IncognitoRulesEditor.showsRow(
                                        moduleID: module.id,
                                        rowID: row.id,
                                        incognitoPackRulesOnly: packOnly
                                    ) {
                                        revealRow(module: module, row: $row)
                                    }
                                }
                            } else {
                                Toggle(isOn: $module.enabled) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(module.title)
                                            .font(.headline)
                                            .foregroundStyle(HuntColor.paper)
                                        Text(module.blurb)
                                            .font(.footnote)
                                            .foregroundStyle(HuntColor.muted)
                                    }
                                }
                                .tint(HuntColor.signal)
                                if module.enabled {
                                    ForEach($module.rows) { $row in
                                        if IncognitoRulesEditor.showsRow(
                                            moduleID: module.id,
                                            rowID: row.id,
                                            incognitoPackRulesOnly: packOnly
                                        ) {
                                            rowControl(row: $row)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }
                }
            }
            .padding(20)
        }
        .background(HuntColor.ink)
    }

    @ViewBuilder
    private func revealRow(module: VisualModule, row: Binding<VisualRow>) -> some View {
        let gated = module.id == "reveal_fuzzy" || module.id == "reveal_seekers"
        if !gated
            || RevealFormVisibility.shows(
                rowID: row.wrappedValue.id,
                moduleID: module.id,
                modules: store.modules
            ) {
            rowControl(row: row, moduleID: gated ? module.id : nil)
        }
    }

    @ViewBuilder
    private func rowControl(row: Binding<VisualRow>, moduleID: String? = nil) -> some View {
        let help = RevealFormVisibility.help(
            rowID: row.wrappedValue.id,
            moduleID: moduleID,
            modules: store.modules
        )
        let trackerLocked = row.wrappedValue.id == "tracker_enabled"
            && !TrackerAvailability.isAllowed(modules: store.modules)
        VStack(alignment: .leading, spacing: 4) {
            switch row.wrappedValue.control {
            case .toggle:
                Toggle(row.wrappedValue.title, isOn: row.flag)
                    .tint(HuntColor.signal)
                    .foregroundStyle(HuntColor.paper)
                    .disabled(trackerLocked)
                    .onChange(of: row.wrappedValue.flag) { _, _ in
                        if row.wrappedValue.id == "hints_enabled" {
                            store.syncTrackerAvailability()
                        }
                    }
            case let .stepper(min, max, step, suffix, _):
                if row.wrappedValue.stepperRangeIsUsable {
                    Stepper(
                        value: Binding(
                            get: { Swift.min(max, Swift.max(min, row.wrappedValue.number)) },
                            set: { row.wrappedValue.number = Swift.min(max, Swift.max(min, $0)) }
                        ),
                        in: min...max,
                        step: step
                    ) {
                        HStack {
                            Text(row.wrappedValue.title)
                            Spacer()
                            Text(stepperLabel(row.wrappedValue.number, suffix: suffix))
                                .foregroundStyle(HuntColor.signal)
                                .monospacedDigit()
                        }
                        .foregroundStyle(HuntColor.paper)
                    }
                } else {
                    Text("\(row.wrappedValue.title) \(stepperLabel(row.wrappedValue.number, suffix: suffix))")
                        .foregroundStyle(HuntColor.paper)
                }
            case let .options(display, values):
                let labels = display.count == values.count ? display : values
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.wrappedValue.title)
                        .font(.subheadline)
                        .foregroundStyle(HuntColor.muted)
                    if values.isEmpty {
                        Text("No choices")
                            .font(.footnote)
                            .foregroundStyle(HuntColor.muted)
                    } else {
                        Picker(row.wrappedValue.title, selection: optionSelection(row: row, values: values)) {
                            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                                Text(index < labels.count ? labels[index] : value).tag(value)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            if let help, !help.isEmpty {
                Text(help)
                    .font(.caption)
                    .foregroundStyle(HuntColor.muted)
            } else if trackerLocked {
                Text("Unavailable for Hot/cold or Persistent location.")
                    .font(.caption)
                    .foregroundStyle(HuntColor.muted)
            }
        }
    }

    /// Selection is the schema string, clamped into the option list.
    private func optionSelection(row: Binding<VisualRow>, values: [String]) -> Binding<String> {
        Binding(
            get: {
                let choice = min(max(0, row.wrappedValue.choice), values.count - 1)
                return values[choice]
            },
            set: { newValue in
                if let index = values.firstIndex(of: newValue) {
                    row.wrappedValue.choice = index
                }
                if ["location_mode", "persistence"].contains(row.wrappedValue.id) {
                    store.syncTrackerAvailability()
                }
            }
        )
    }

    private func stepperLabel(_ value: Double, suffix: String) -> String {
        let number = value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
        return suffix.isEmpty ? number : "\(number) \(suffix)"
    }
}
