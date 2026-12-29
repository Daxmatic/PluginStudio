//
//  PresetEditor.swift
//  MPC UI Studio
//
//  The selected preset: its name, where it sits in the MPC's tree, what it starts from, and its values.
//

import SwiftUI

struct PresetEditor: View {
    let bank: PresetBank
    let entry: PresetEntry
    let params: ParameterTable

    private var earlier: [PresetEntry] {
        guard let at = bank.entries.firstIndex(where: { $0.id == entry.id }) else { return [] }
        return Array(bank.entries[..<at])
    }

    private var unset: [PluginParameter] {
        params.parameters.filter { p in p.stringID != nil && !entry.values.contains { $0.id == p.stringID } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { sections }
    }

    @ViewBuilder
    private var sections: some View {
        SectionBox("Preset") {
            TextField("Name", text: text(\.name)).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Folder", text: text(\.folder)).textFieldStyle(.roundedBorder)
                    .help("Where it sits in the MPC's browser: Bass, Pads, Leads…")
                TextField("Group", text: text(\.group)).textFieldStyle(.roundedBorder)
                    .help("A collection above the folder (Factory, Expansion 1). Needs a folder")
            }
            HStack {
                Toggle("Number", isOn: Binding(get: { entry.number != nil },
                                               set: { on in bank.update(entry.id) { $0.number = on ? (bank.entries.first?.id == entry.id ? 0 : 1) : nil } }))
                    .help("Off: one more than the preset before")
                if let number = entry.number {
                    Stepper(value: Binding(get: { number }, set: { n in bank.update(entry.id) { $0.number = n } }), in: 0...9999) {
                        Text("\(number)").monospacedDigit()
                    }
                }
            }
            Picker("Starts from", selection: text(\.base)) {
                Text("Parameter defaults").tag("")
                ForEach(earlier) { Text($0.name).tag($0.name) }
                if entry.base.hasPrefix("program:") { Text(entry.base).tag(entry.base) }
            }
        }

        SectionBox("Values (\(entry.values.count))") {
            if params.isEmpty {
                Text("No params.json found for this project, so values cannot be picked by name.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(entry.values) { value in
                PresetValueRow(parameter: params.parameters.first { $0.stringID == value.id }, id: value.id,
                               value: valueBinding(value.id),
                               remove: { bank.update(entry.id) { $0.values.removeAll { $0.id == value.id } } })
            }
            PopoverMenu(keepsButtonStyle: true) {
                Label("Set a parameter", systemImage: "plus")
            } content: { close in
                ForEach(unset) { p in
                    PopoverMenuItem(title: "\(p.name) (\(p.stringID ?? ""))") {
                        bank.update(entry.id) { $0.values.append(PresetValue(id: p.stringID ?? "", value: startValue(of: p))) }
                        close()
                    }
                }
            }
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(unset.isEmpty)
            .help("Add a parameter this preset sets. Everything left out keeps the value it starts from")
        }
    }

    private func text(_ key: WritableKeyPath<PresetEntry, String>) -> Binding<String> {
        Binding(get: { entry[keyPath: key] }, set: { new in bank.update(entry.id) { $0[keyPath: key] = new } })
    }

    private func valueBinding(_ id: String) -> Binding<JSON> {
        Binding(get: { entry.values.first { $0.id == id }?.value ?? .null },
                set: { new in bank.update(entry.id) { e in
                    if let i = e.values.firstIndex(where: { $0.id == id }) { e.values[i].value = new }
                } })
    }

    /// A sensible first value: the default, as the parameter's own kind.
    private func startValue(of p: PluginParameter) -> JSON {
        if p.isChoice, let first = p.choices.first {
            let index = Int(p.defaultValue ?? 0)
            return .string(p.choices.indices.contains(index) ? p.choices[index] : first)
        }
        if p.kind == .bool { return .bool((p.defaultValue ?? 0) != 0) }
        let number = p.defaultValue ?? p.minValue ?? 0
        return p.kind == .int ? .int(Int(number.rounded())) : .double(number)
    }
}
