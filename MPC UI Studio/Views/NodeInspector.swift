//
//  NodeInspector.swift
//  MPC UI Studio
//
//  The Inspector for one widget: binding, geometry, swapping, its properties and behaviour.
//

import SwiftUI

struct NodeInspector: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    @State private var showSwap = false
    @State private var definitionName = ""
    @State private var showEverywhere = false
    @State private var showRaw = false

    var body: some View {
        let editable = skin.isEditable
        VStack(alignment: .leading, spacing: 18) {
            header

            if node.sharedDefinition != nil, node.depth > 0 {
                Label("Part of the shared component “\(node.sharedDefinition ?? "")”. Changes affect every place it is used.",
                      systemImage: "link")
                    .font(.callout).foregroundStyle(.orange)
            }

            if node.isContainer, let child = firstChild {
                Button("Edit component “\(node.sharedDefinition ?? node.type)”") { skin.selection = [child.id] }
                    .buttonStyle(.link)
                    .help("Select the first widget inside this component; changes there apply to every use")
            }
            if bindsParameter { bindingSection }
            if node.type == "Envelope" { envelopeSection }
            NodeGeometrySection(skin: skin, node: node)
            if swappable {
                Button { showSwap = true } label: { Label("Swap component…", systemImage: "arrow.triangle.2.circlepath") }
                    .help("Replace this widget with another from the Library or My Components. It keeps its parameter and position")
                    .buttonStyle(.bordered)
                    .disabled(!editable)
                    .popover(isPresented: $showSwap, arrowEdge: .leading) { SwapPopover(skin: skin, node: node, dismiss: { showSwap = false }) }
            }
            if node.depth == 0 { MovePageButton(skin: skin, nodes: [node]) }
            if swappable {
                let like = skin.componentsLike(node).count
                Button {
                    let n = skin.selectAllLike(node)
                    model.statusMessage = "Selected \(n) component\(n == 1 ? "" : "s") like “\(node.name)”"
                } label: { Label("Select all like this (\(like))", systemImage: "square.on.square.dashed") }
                    .buttonStyle(.bordered)
                    .disabled(like < 2)
                    .help("Select every component of this kind on the page, to swap or restyle them together")
            }
            if model.canSwapEverywhere(node) {
                Button { showEverywhere = true } label: { Label("Swap everywhere…", systemImage: "arrow.triangle.2.circlepath.circle") }
                    .buttonStyle(.bordered)
                    .disabled(!editable)
                    .help("Restyle this widget in every use of the shared component “\(node.sharedDefinition ?? "")”")
                    .popover(isPresented: $showEverywhere, arrowEdge: .leading) {
                        SwapPopover(skin: skin, node: node, everywhere: true, dismiss: { showEverywhere = false })
                    }
            }
            PropertySection(skin: skin, node: node)
            NodeBehaviourSection(skin: skin, node: node)
            DisclosureGroup("Raw JSON", isExpanded: $showRaw) {
                Text(JSONWriter.string(node.data))
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .disabled(!editable)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 10) {
            Image(systemName: node.category.symbol).font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: Binding(get: { node.name }, set: { skin.rename(node, to: $0) }))
                    .textFieldStyle(.plain).font(.headline)
                Text(node.isContainer ? "Component · \(node.type)" : node.type).font(.caption).foregroundStyle(.secondary)
            }
        }
        // The shared component's own name (what Layers shows after "component ·"). Changing it renames it for every copy.
        if node.depth == 0, node.isContainer, !node.isImported, skin.definitionKeys.contains(node.type) {
            HStack(spacing: 6) {
                Text("Component").font(.caption).foregroundStyle(.secondary)
                TextField("Component name", text: $definitionName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(applyDefinitionName)
                Button("Rename", action: applyDefinitionName)
                    .disabled(!skin.canNameDefinition(definitionName, replacing: node.type) || definitionName.trimmingCharacters(in: .whitespaces) == node.type)
                    .help("Rename the shared component for every copy of it. The name must not be used by another component")
            }
            .onAppear { definitionName = node.type }
            .onChange(of: node.type) { definitionName = node.type }
        }
        }
    }

    private func applyDefinitionName() {
        let target = definitionName.trimmingCharacters(in: .whitespaces)
        guard skin.renameDefinition(node.type, to: target) else { return }
        model.statusMessage = "Renamed the component to “\(target)”"
    }

    /// The first widget inside this component.
    private var firstChild: SceneNode? {
        guard let nodes = skin.currentTab?.nodes, let at = nodes.firstIndex(where: { $0.id == node.id }),
              nodes.indices.contains(at + 1), nodes[at + 1].depth > node.depth else { return nil }
        return nodes[at + 1]
    }

    /// The envelope's stages each read their own parameter, stored in the widget's data rather than as a mapping.
    private var envelopeSection: some View {
        SectionBox("Envelope stages") {
            ForEach(skin.params.isEmpty ? [] : EnvelopeShape.adsrKeys, id: \.self) { key in
                if let text = node.data[key]?.stringValue {
                    let current = ParameterTable.parameterIndex(of: text)
                    let title = String(key.dropLast("Handle".count)).capitalized
                    Picker(title, selection: Binding(
                        get: { current ?? -1 },
                        set: { skin.setData(key, .string($0 >= 0 ? "Parameter \($0)" : "Invalid"), on: node) })) {
                        Text("Unbound").tag(-1)
                        ForEach(skin.params.parameters) { p in
                            Text("\(p.index) · \(p.name)").tag(p.index)
                        }
                    }
                }
            }
            if skin.params.isEmpty {
                Text("No params.json found near this skin, so the stages cannot be picked by name.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var bindsParameter: Bool { node.handle != nil || ["Knob", "Slider", "Button", "Label"].contains(node.type) || node.isContainer }
    /// Any top-level widget can be swapped, including labels and reusable components from other plugins.
    private var swappable: Bool { node.depth == 0 }

    private var bindingSection: some View {
        SectionBox("Binding") {
            let current = node.handle.flatMap(ParameterTable.parameterIndex(of:))
            if skin.params.isEmpty {
                LabeledContent("Parameter") {
                    Stepper(value: Binding(get: { current ?? 0 }, set: { skin.bind(node, toParameter: $0) }), in: 0...255) {
                        Text(current.map { "Parameter \($0)" } ?? "Unbound").monospacedDigit()
                    }
                }
                Text("No params.json found near this skin, so parameters are shown by index.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Picker("Parameter", selection: Binding(get: { current ?? -1 }, set: { if $0 >= 0 { skin.bind(node, toParameter: $0) } })) {
                    if current == nil { Text("Unbound").tag(-1) }
                    ForEach(skin.params.parameters) { p in
                        Text("\(p.index) · \(p.name)\(p.unit.isEmpty ? "" : " (\(p.unit))")").tag(p.index)
                    }
                }
                if let p = current.flatMap({ skin.params.parameter(at: $0) }) {
                    if p.isChoice { radioAdvice(for: p) }
                    choiceList(for: p)
                }
            }
            if let current {
                sharedWiring(parameter: current)
                Button("Remove this widget's mapping", systemImage: "minus.circle") { skin.unbind(node, parameter: current) }
                    .controlSize(.small)
                    .help("Unbind this widget from Parameter \(current)")
            }
            wiring
        }
    }

    /// Other widgets on the same parameter, each with a way to select it or cut its mapping.
    @ViewBuilder
    private func sharedWiring(parameter: Int) -> some View {
        let others = skin.otherEntries(wiredTo: parameter, besides: node)
        if !others.isEmpty {
            DisclosureGroup("Also on this parameter (\(others.count))") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(others) { other in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(other.name).lineLimit(1)
                                Text(other.type).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button { skin.selection = [other.id] } label: { Image(systemName: "scope") }
                                .buttonStyle(.borderless).help("Select it")
                            Button { skin.unbind(other, parameter: parameter) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).help("Remove its mapping to Parameter \(parameter)")
                        }
                    }
                }
            }
            .font(.caption)
        }
    }

    /// The plugin's own choices for a choice parameter, so the skin's labels can be checked against them.
    @ViewBuilder
    private func choiceList(for p: PluginParameter) -> some View {
        if p.isChoice, !p.choices.isEmpty {
            DisclosureGroup("Plugin choices (\(p.choices.count))") {
                Text(p.choices.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .font(.caption)
        }
    }

    /// Everything the widget reads: each input of the component and what it is wired to. Both sides are free
    /// text, so any target the MPC accepts can be typed. Swapping the component keeps these.
    @ViewBuilder
    private var wiring: some View {
        let pairs = skin.remapPairs(of: node)
        DisclosureGroup("Handle remapping (\(pairs.count))") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { n, pair in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            TextField("Input", text: Binding(get: { pair.key }, set: { setPair(n, key: $0, value: pair.value) }))
                            Text("→")
                            TextField("Target", text: Binding(get: { pair.value }, set: { setPair(n, key: pair.key, value: $0) }))
                            Button { removePair(n) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).help("Remove this mapping")
                        }
                        .textFieldStyle(.roundedBorder)
                        if let index = ParameterTable.parameterIndex(of: pair.value), let p = skin.params.parameter(at: index) {
                            Text("\(index) · \(p.name)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Add mapping") { setPairs(pairs + [(key: "Data", value: "Parameter 0")]) }
                    .controlSize(.small)
                Text("Targets can be Parameter N, Parameter/Named/<name>, PageIndex, Local/<range>/<id>, or wrapped as IndexedEnabling/i/n/…, RangedEnabling/lo/hi/…, NonZero/…, Invert/…")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    private func setPairs(_ pairs: [(key: String, value: String)]) { skin.setRemap(node, pairs: pairs) }

    private func setPair(_ n: Int, key: String, value: String) {
        var pairs = skin.remapPairs(of: node)
        guard pairs.indices.contains(n) else { return }
        pairs[n] = (key, value)
        setPairs(pairs)
    }

    private func removePair(_ n: Int) {
        var pairs = skin.remapPairs(of: node)
        guard pairs.indices.contains(n) else { return }
        pairs.remove(at: n)
        setPairs(pairs)
    }

    /// Choice parameters get explicit advice on radio buttons versus knob + menu.
    @ViewBuilder
    private func radioAdvice(for p: PluginParameter) -> some View {
        let verdict = RadioLabelRule.evaluate(choices: p.choices)
        switch verdict.outcome {
        case .fits(let labels):
            Label("Radio captions: \(labels.joined(separator: " · "))", systemImage: "checkmark.circle")
                .font(.caption).foregroundStyle(.green)
        case .useKnobWithMenu(let reason):
            Label("Use a knob with a menu overlay: \(reason).", systemImage: "dial.medium")
                .font(.caption).foregroundStyle(.orange)
        }
    }
}
