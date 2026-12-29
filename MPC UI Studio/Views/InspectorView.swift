//
//  InspectorView.swift
//  MPC UI Studio
//
//  The widget inspector.  It edits only keys that already exist on a widget,
//  so the MPC's per-version key requirements can never be broken from here;
//  changing a widget's kind is done with "Swap component", which regenerates
//  it properly.
//

import AppKit
import SwiftUI

// MARK: - Skin helpers used by the inspector

extension SkinDocument {
    /// Write a value inside a widget's `data` at a nested path (for example textStyle → font → height).
    func setData(at sub: JSONPath, _ value: JSON, on node: SceneNode) {
        edit { $0.setValue(value, at: node.path + [.key("componentData"), .key("data")] + sub) }
    }
}

struct InspectorView: View {
    let skin: SkinDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let nodes = skin.selectedNodes
                switch nodes.count {
                case 0: TabInspector(skin: skin)
                case 1: NodeInspector(skin: skin, node: nodes[0])
                default: MultiInspector(skin: skin, nodes: nodes)
                }
            }
            .padding(14)
        }
        .disabled(false)
    }
}

// MARK: - Tab

private struct TabInspector: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    @State private var confirmRecolour = false

    var body: some View {
        if let tab = skin.currentTab {
            SectionBox("Page") {
                LabeledContent("Name") {
                    TextField("Name", text: Binding(get: { tab.name }, set: { skin.setTabName($0, tab: tab) }))
                        .textFieldStyle(.roundedBorder)
                }
                LabeledContent("Function key") { Text("F\(tab.fnKeyIndex + 1)\(tab.fnKeySubIndex > 0 ? " · sub \(tab.fnKeySubIndex)" : "")") }
                LabeledContent("Controls") { Text("\(tab.nodes.filter { !$0.isContainer }.count)") }
            }
            SectionBox("Background") {
                ColorPicker("Colour", selection: Binding(
                    get: { ARGB.color(tab.backgroundColour) },
                    set: { skin.setTabBackground(colour: ARGB.hex($0), image: tab.backgroundImage ?? "", tab: tab) }),
                    supportsOpacity: true)
                ImagePickerRow(skin: skin, title: "Image", current: tab.backgroundImage ?? "") { name in
                    skin.setTabBackground(colour: tab.backgroundColour ?? "ff000000", image: name, tab: tab)
                }
                Button("Use \(model.theme.name) page colour") {
                    skin.setTabBackground(colour: model.theme.page.argbString, image: tab.backgroundImage ?? "", tab: tab)
                }
                    .help("Set the page background to the current theme's colour")
            }
            SectionBox("Theme") {
                Button { confirmRecolour = true } label: {
                    Label("Recolour skin to \(model.theme.name)…", systemImage: "paintpalette")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!skin.isEditable)
                Text("Maps backgrounds, text, bars and accents onto the theme. Pictures are not changed.")
                    .help("Map every colour in this skin onto the current theme. You can undo it")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .confirmationDialog("Recolour the whole skin?", isPresented: $confirmRecolour, titleVisibility: .visible) {
                let preview = skin.recolourPreview(to: model.theme)
                Button("Recolour \(preview.total) colours") {
                    let changed = skin.recolour(to: model.theme)
                    model.statusMessage = "Recoloured \(changed) colours to \(model.theme.name)"
                }
                    .help("Recolour the whole skin now. You can undo it")
                Button("Cancel", role: .cancel) {}
                    .help("Close without recolouring")
            } message: {
                let p = skin.recolourPreview(to: model.theme)
                Text("\(p.backgrounds) backgrounds, \(p.text) text, \(p.accents) accents and \(p.other) other colours become “\(model.theme.name)”. You can undo this.")
            }
            Text("Select a control on the canvas or in Layers to edit it.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Single node

private struct NodeInspector: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    @State private var showSwap = false
    @State private var showScale = false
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
            geometrySection
            fitComponentButton
            if swappable {
                Button { showSwap = true } label: { Label("Swap component…", systemImage: "arrow.triangle.2.circlepath") }
                    .help("Replace this widget with another from the Library or My Components. It keeps its parameter and position")
                    .buttonStyle(.bordered)
                    .disabled(!editable)
                    .popover(isPresented: $showSwap, arrowEdge: .leading) { SwapPopover(skin: skin, node: node, dismiss: { showSwap = false }) }
            }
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
            behaviourSection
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
        HStack(spacing: 10) {
            Image(systemName: node.category.symbol).font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: Binding(get: { node.name }, set: { skin.rename(node, to: $0) }))
                    .textFieldStyle(.plain).font(.headline)
                Text(node.isContainer ? "Component · \(node.type)" : node.type).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The first widget inside this component.
    private var firstChild: SceneNode? {
        guard let nodes = skin.currentTab?.nodes, let at = nodes.firstIndex(where: { $0.id == node.id }),
              nodes.indices.contains(at + 1), nodes[at + 1].depth > node.depth else { return nil }
        return nodes[at + 1]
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

    private var geometrySection: some View {
        SectionBox("Geometry") {
            if skin.canMove(node) {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow { numberField("X", node.rect.minX) { move(x: $0) }; numberField("Y", node.rect.minY) { move(y: $0) } }
                    GridRow { numberField("W", node.rect.width) { resize(w: $0) }; numberField("H", node.rect.height) { resize(h: $0) } }
                }
                HStack {
                    Button("Snap to slot") { skin.setRect(id: node.id, to: nearestSlot()) }
                        .help("Move and size this control to the nearest 278 × 107 slot of the 4 × 4 grid")
                    Button("Fit in slot") { model.scale(node, toFit: nearestSlot(), within: skin.currentTab?.row(containing: node.rect)) }
                        .disabled(!model.canScale(node))
                        .help("Scale the control and its artwork evenly to fit the nearest slot, centred")
                    Button("Fill screen") { skin.setRect(id: node.id, to: MPCScreen.tabArea) }
                        .help("Cover the whole 1280 × 628 page")
                }
                .controlSize(.small)
                if model.canScale(node) {
                    Button { showScale = true } label: { Label("Scale with artwork…", systemImage: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(.bordered)
                        .help("Resizes the widget and redraws its pictures at the new size. Changing W and H above only changes the box.")
                        .popover(isPresented: $showScale, arrowEdge: .leading) {
                            ScalePopover(skin: skin, node: node, dismiss: { showScale = false })
                        }
                }
            } else {
                Text("\(node.boundsKind) bounds — position is not edited here so the MPC's layout stays intact.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Fit the whole component this node belongs to (all its entries, and what is inside it) into the nearest slot.
    /// Works from any part, so selecting a component's focus frame is enough.
    @ViewBuilder
    private var fitComponentButton: some View {
        if let top = skin.topLevelNode(of: node), skin.isEditable {
            let count = 1 + skin.companions(of: top).count
            Button {
                model.fitGroupToSlot(containing: node)
            } label: {
                Label(count > 1 ? "Fit component (\(count) entries) to slot" : "Fit component to slot", systemImage: "rectangle.center.inset.filled")
            }
            .buttonStyle(.bordered)
            .help("Shrink the whole component to the nearest 278 × 107 slot if it is larger, then centre it there")
        }
    }

    /// The slot of the 4 × 4 grid nearest the widget's top-left corner.
    private func nearestSlot() -> CGRect {
        let x = QLinks.slotX.min { abs($0 - node.rect.minX) < abs($1 - node.rect.minX) } ?? QLinks.slotX[0]
        let y = QLinks.slotY.min { abs($0 - node.rect.minY) < abs($1 - node.rect.minY) } ?? QLinks.slotY[0]
        return CGRect(x: x, y: y, width: 278, height: 107)
    }

    private func numberField(_ title: String, _ value: CGFloat, set: @escaping (CGFloat) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 14)
            TextField(title, value: Binding(get: { Double(value) }, set: { set(CGFloat($0)) }),
                      format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
        }
    }

    private func move(x: CGFloat? = nil, y: CGFloat? = nil) {
        var r = node.rect
        if let x { r.origin.x = x }
        if let y { r.origin.y = y }
        skin.setRect(id: node.id, to: r)
    }

    private func resize(w: CGFloat? = nil, h: CGFloat? = nil) {
        var r = node.rect
        if let w { r.size.width = max(1, w) }
        if let h { r.size.height = max(1, h) }
        skin.setRect(id: node.id, to: r)
    }

    private var behaviourSection: some View {
        SectionBox("Behaviour") {
            behaviourPicker("Visible", key: "whenVisible", options: ["Always", "WhenFocussed", "WhenNotFocussed", "Never"],
                            fallback: node.whenVisible,
                            help: "When this widget is shown: always, only while it has focus, only while it does not, or never")
            behaviourPicker("Hardware focus", key: "acceptsHWFocus", options: ["Yes", "No", "Children"], fallback: "Yes",
                            help: "Whether the MPC hardware focus (the Q-Link knobs) can select this widget")
            behaviourPicker("If no data", key: "showWhenDataModelInvalid", options: ["Show", "Hide"], fallback: "Show",
                            help: "Whether the widget stays visible while its parameter has no data")
            behaviourPicker("Bounds type", key: "boundsType", options: ["Absolute", "Proportional", "Relative"], fallback: node.boundsKind,
                            help: "How the position is read: in pixels, as a share of the parent, or relative to it")
            ShowOnlyWhen(skin: skin, node: node)
        }
    }

    private func behaviourPicker(_ title: String, key: String, options: [String], fallback: String, help: String) -> some View {
        let current = node.boundsKindValue(key, in: skin) ?? fallback
        return Picker(title, selection: Binding(get: { current }, set: { skin.setBoundsField(key, $0, on: node) })) {
            ForEach(options + (options.contains(current) ? [] : [current]), id: \.self) { Text($0).tag($0) }
        }
        .help(help)
    }
}

/// Builds the IndexedEnabling handle that shows a widget only for one choice of a parameter.
private struct ShowOnlyWhen: View {
    let skin: SkinDocument
    let node: SceneNode
    @State private var parameter = 0
    @State private var choice = 0
    @State private var open = false

    var body: some View {
        let choices = skin.params.parameters.filter { $0.isChoice || $0.kind == .bool }
        DisclosureGroup("Show only when…", isExpanded: $open) {
            VStack(alignment: .leading, spacing: 6) {
                if choices.isEmpty {
                    Text("This plugin has no choice parameters.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Picker("Parameter", selection: $parameter) {
                        ForEach(choices) { p in Text("\(p.index) · \(p.name)").tag(p.index) }
                    }
                    let info = skin.params.parameter(at: parameter)
                    let count = max(info?.choices.count ?? 2, 2)
                    Picker("equals", selection: $choice) {
                        ForEach(0..<count, id: \.self) { i in
                            Text(info?.choices.indices.contains(i) == true ? info?.choices[i] ?? "\(i)" : "\(i)").tag(i)
                        }
                    }
                    HStack {
                        Button("Apply") { skin.showOnly(node, whenParameter: parameter, equals: choice, of: count) }
                        Button("Clear") { skin.clearShowOnly(node) }
                    }
                    .controlSize(.small)
                    Text("Writes bounds version 2 with an IndexedEnabling handle in additionalInvalidatingHandles.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            if let c = skin.showOnlyCondition(of: node) { parameter = c.parameter; choice = c.choice; open = true }
            else if let first = skin.params.parameters.first(where: { $0.isChoice || $0.kind == .bool }) { parameter = first.index }
        }
    }
}

private extension SceneNode {
    /// Reads a string field from this node's `bounds` object.
    func boundsKindValue(_ key: String, in skin: SkinDocument) -> String? {
        skin.tui.value(at: path + [.key("bounds"), .key(key)])?.stringValue
    }
}

// MARK: - Properties

private struct PropertySection: View {
    let skin: SkinDocument
    let node: SceneNode

    private static let enums: [String: [String]] = [
        "dragOrientation": ["Horizontal", "Vertical", "AbsoluteRotaryKnob"],
        "polarity": ["UniPolar", "BiPolar"],
        "direction": ["Vertical", "Horizontal"],
        "revealType": ["Normal", "Inverted", "Bipolar"],
        "gestureBehaviour": ["Instant", "Hold"]
    ]
    private static let readOnly: Set<String> = ["version", "knobType", "sliderType", "imageType", "overlayType"]
    private static let imageKeys: Set<String> = ["filmStrip", "image", "onImage", "offImage", "thumbImage", "revealedImage", "foregroundImage", "backgroundImage"]

    var body: some View {
        let members = uniqueMembers()
        if !members.isEmpty {
            SectionBox("Widget") {
                ForEach(members, id: \.key) { member in row(member.key, member.value) }
            }
        }
    }

    private func uniqueMembers() -> [JSONObject.Member] {
        var seen = Set<String>()
        return (node.data.objectValue?.members ?? []).filter { !Self.readOnly.contains($0.key) && seen.insert($0.key).inserted }
    }

    @ViewBuilder
    private func row(_ key: String, _ value: JSON) -> some View {
        switch value {
        case .bool(let b):
            Toggle(label(key), isOn: Binding(get: { b }, set: { skin.setData(key, .bool($0), on: node) }))
        case .number:
            LabeledContent(label(key)) {
                TextField(key, value: Binding(get: { value.doubleValue ?? 0 }, set: { skin.setData(key, number($0, like: value), on: node) }),
                          format: .number.precision(.fractionLength(0...3)))
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 90).monospacedDigit()
            }
        case .string(let s):
            stringRow(key, s)
        case .object where key == "textStyle":
            TextStyleEditor(skin: skin, node: node, style: value)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func stringRow(_ key: String, _ s: String) -> some View {
        if key == "type", node.type == "Label" {
            Picker("Shows", selection: Binding(get: { s }, set: { skin.setData(key, .string($0), on: node) })) {
                Text("Name").tag("Name"); Text("Value").tag("Value"); Text("Fixed text").tag("Text")
            }
        } else if let options = Self.enums[key] {
            Picker(label(key), selection: Binding(get: { s }, set: { skin.setData(key, .string($0), on: node) })) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
        } else if key.lowercased().hasSuffix("colour") {
            ColorPicker(label(key), selection: Binding(get: { ARGB.color(s) }, set: { skin.setData(key, .string(ARGB.hex($0)), on: node) }),
                        supportsOpacity: true)
        } else if Self.imageKeys.contains(key) {
            ImagePickerRow(skin: skin, title: label(key), current: s) { skin.setData(key, .string($0), on: node) }
        } else {
            LabeledContent(label(key)) {
                TextField(key, text: Binding(get: { s }, set: { skin.setData(key, .string($0), on: node) }))
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    /// Keep integers as integers so the JSON stays faithful to the MPC's types.
    private func number(_ v: Double, like old: JSON) -> JSON {
        if case .number(let raw) = old, !raw.contains("."), !raw.lowercased().contains("e") { return .int(Int(v.rounded())) }
        return .double(v)
    }

    private func label(_ key: String) -> String {
        // "numButtonsInGroup" → "Num buttons in group"
        var out = ""
        for (i, ch) in key.enumerated() {
            if ch.isUppercase, i > 0 { out += " " + ch.lowercased() } else { out += i == 0 ? ch.uppercased() : String(ch) }
        }
        return out
    }
}

// MARK: - Image picker

struct ImagePickerRow: View {
    let skin: SkinDocument
    let title: String
    let current: String
    let set: (String) -> Void
    /// Listed off the main thread, again after each edit (applying a style or Fix all adds pictures).
    @State private var images: [String] = []

    var body: some View {
        LabeledContent(title) {
            Menu {
                Button("None") { set("") }
                Divider()
                ForEach(images, id: \.self) { name in
                    Button(name) { set(name) }
                }
            } label: {
                Text(current.isEmpty ? "None" : (current as NSString).lastPathComponent)
                    .lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.borderlessButton)
                .help("Choose a picture from the skin folder")
        }
        .task(id: skin.revision) { images = await Self.listImages(in: skin.folder) }
    }

    @concurrent
    private static func listImages(in folder: URL) async -> [String] {
        SkinDocument.images(in: folder)
    }
}

// MARK: - Multiple selection

private struct MultiInspector: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let nodes: [SceneNode]
    @State private var showScale = false
    @State private var showSwapAll = false
    @State private var percent = 100.0

    var body: some View {
        let union = nodes.map(\.rect).reduce(nodes[0].rect) { $0.union($1) }
        let components = skin.componentTops(of: nodes)
        SectionBox("\(nodes.count) controls selected") {
            if components.count > 1 {
                Button { showSwapAll = true } label: { Label("Swap \(components.count) components…", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(.bordered)
                    .help("Replace all the selected components with one from the Library or My Components. Each keeps its parameters and position")
                    .popover(isPresented: $showSwapAll, arrowEdge: .leading) {
                        SwapPopover(skin: skin, node: components[0], batch: components, dismiss: { showSwapAll = false })
                    }
            }
            Text("Align").font(.caption).foregroundStyle(.secondary)
            HStack {
                alignButton("align.horizontal.left", "Left") { r in CGRect(x: union.minX, y: r.minY, width: r.width, height: r.height) }
                alignButton("align.horizontal.center", "Centre") { r in CGRect(x: union.midX - r.width / 2, y: r.minY, width: r.width, height: r.height) }
                alignButton("align.horizontal.right", "Right") { r in CGRect(x: union.maxX - r.width, y: r.minY, width: r.width, height: r.height) }
                Divider().frame(height: 18)
                alignButton("align.vertical.top", "Top") { r in CGRect(x: r.minX, y: union.minY, width: r.width, height: r.height) }
                alignButton("align.vertical.center", "Middle") { r in CGRect(x: r.minX, y: union.midY - r.height / 2, width: r.width, height: r.height) }
                alignButton("align.vertical.bottom", "Bottom") { r in CGRect(x: r.minX, y: union.maxY - r.height, width: r.width, height: r.height) }
            }
            Text("Distribute").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button { distribute(horizontal: true) } label: { Label("Horizontally", systemImage: "distribute.horizontal.center") }
                    .help("Space the selected widgets evenly from left to right")
                Button { distribute(horizontal: false) } label: { Label("Vertically", systemImage: "distribute.vertical.center") }
                    .help("Space the selected widgets evenly from top to bottom")
            }
            .disabled(nodes.count < 3)
            Text("Scale").font(.caption).foregroundStyle(.secondary)
            Button { percent = 100; showScale = true } label: { Label("Scale group with artwork…", systemImage: "arrow.up.left.and.arrow.down.right") }
                .buttonStyle(.bordered)
                .help("Resizes the whole selection about its centre and redraws the pictures. Stays inside the Q-Link row when the group is in one.")
                .popover(isPresented: $showScale, arrowEdge: .leading) { groupScalePopover }
        }
        .disabled(!skin.isEditable)
    }

    private var groupScalePopover: some View {
        let union = nodes.map(\.rect).reduce(nodes[0].rect) { $0.union($1) }
        let skipped = nodes.filter { !model.canScale($0) }.count
        return VStack(alignment: .leading, spacing: 12) {
            Text("Scale \(nodes.count) widgets").font(.headline)
            HStack {
                Slider(value: $percent, in: 25...200, step: 1)
                Text("\(Int(percent)) %").monospacedDigit().frame(width: 52, alignment: .trailing)
            }
            Text("\(Int(union.width)) × \(Int(union.height))  →  \(Int((union.width * percent / 100).rounded())) × \(Int((union.height * percent / 100).rounded()))")
                .font(.callout.monospacedDigit())
            if skipped > 0 {
                Label("\(skipped) shared or proportional widget\(skipped == 1 ? "" : "s") keep their size and only move.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Label text keeps its font size. Scale labels up only if you also check the size in Text.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { showScale = false }
                    .help("Close without scaling")
                Button("Apply") {
                    model.scaleGroup(nodes, by: percent / 100)
                    showScale = false
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(abs(percent - 100) < 1)
                    .help("Scale the selected widgets by this percentage")
            }
        }
        .padding(14).frame(width: 340)
    }

    private func alignButton(_ symbol: String, _ help: String, _ target: @escaping (CGRect) -> CGRect) -> some View {
        Button {
            skin.beginGesture()
            for node in nodes { skin.setRect(id: node.id, to: target(node.rect)) }
            skin.endGesture()
        } label: { Image(systemName: symbol) }
            .help(help)
            .buttonStyle(.bordered)
    }

    private func distribute(horizontal: Bool) {
        let sorted = nodes.sorted { horizontal ? $0.rect.midX < $1.rect.midX : $0.rect.midY < $1.rect.midY }
        guard let first = sorted.first, let last = sorted.last, sorted.count > 2 else { return }
        let start = horizontal ? first.rect.midX : first.rect.midY
        let end = horizontal ? last.rect.midX : last.rect.midY
        let step = (end - start) / CGFloat(sorted.count - 1)
        skin.beginGesture()
        for (i, node) in sorted.enumerated() {
            var r = node.rect
            if horizontal { r.origin.x = start + step * CGFloat(i) - r.width / 2 } else { r.origin.y = start + step * CGFloat(i) - r.height / 2 }
            skin.setRect(id: node.id, to: r)
        }
        skin.endGesture()
    }
}

// MARK: - Scale

private struct ScalePopover: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    let dismiss: () -> Void
    @State private var percent = 100.0

    private var row: CGRect? { skin.currentTab?.row(containing: node.rect) }
    private var resulting: CGSize { CGSize(width: node.rect.width * percent / 100, height: node.rect.height * percent / 100) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scale “\(node.name)”").font(.headline)
            Text("Keeps the proportions, the centre and the parameter binding, and redraws the artwork.")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                Slider(value: $percent, in: 25...200, step: 1)
                Text("\(Int(percent)) %").monospacedDigit().frame(width: 52, alignment: .trailing)
            }
            Text("\(Int(node.rect.width)) × \(Int(node.rect.height))  →  \(Int(resulting.width.rounded())) × \(Int(resulting.height.rounded()))")
                .font(.callout.monospacedDigit())

            HStack {
                if let row {
                    Button("Fit to row") {
                        // As tall as the row allows (with its padding); the model keeps it inside the row.
                        let target = CGRect(x: node.rect.midX - row.width / 2, y: row.minY, width: row.width, height: row.height)
                        model.scale(node, toFit: target, within: row)
                        dismiss()
                    }
                    .help("Largest size that fits inside the Q-Link row with a margin")
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .help("Close without scaling")
                Button("Apply") {
                    let size = resulting
                    let target = CGRect(x: node.rect.midX - size.width / 2, y: node.rect.midY - size.height / 2,
                                        width: size.width, height: size.height)
                    model.scale(node, toFit: target, within: row)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(abs(percent - 100) < 1)
                    .help("Scale the widget to this size")
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}

// MARK: - Swap

private struct SwapPopover: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    /// Swap the widget inside its shared component, so every use of the component changes.
    var everywhere = false
    /// More than one component: swap all of them at once.
    var batch: [SceneNode] = []
    let dismiss: () -> Void

    private enum Source: String, CaseIterable { case studio = "Studio", mine = "My Components" }
    @State private var source: Source = .studio
    @State private var matchSize = true
    /// Swap every component like this one on every page, not just the selection.
    @State private var allPages = false
    @State private var category: LibraryCategory

    init(skin: SkinDocument, node: SceneNode, everywhere: Bool = false, batch: [SceneNode] = [], dismiss: @escaping () -> Void) {
        self.skin = skin
        self.node = node
        self.everywhere = everywhere
        self.batch = batch
        self.dismiss = dismiss
        let initial: LibraryCategory = switch node.category {
        case .knob: .knobs
        case .slider: .faders
        case .button: .buttons
        case .label: .text
        case .overlay: .overlays
        default: .panels
        }
        _category = State(initialValue: initial)
    }

    private var swappableTop: Bool { node.depth == 0 && !node.isImported }

    private var allPagesToggle: some View {
        Toggle(isOn: $allPages) {
            Text("Every component like this on all \(skin.tabs.count) pages")
        }
        .disabled(skin.tabs.count < 2)
        .help("Also swap the components of the same kind on every other page. One undo step covers all of them")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if everywhere {
                let uses = model.uses(ofSharedDefinition: node.sharedDefinition ?? "")
                Text("Swap “\(node.name)” everywhere").font(.headline)
                Label("Changes all \(uses) use\(uses == 1 ? "" : "s") of “\(node.sharedDefinition ?? "")”. Each keeps its own parameter. You can undo this.",
                      systemImage: "link")
                    .font(.caption).foregroundStyle(.orange)
            } else if batch.count > 1 {
                Text("Swap \(batch.count) components with…").font(.headline)
                Text("Each keeps its position and its parameters, is fitted to its old area and then to its slot. One undo step.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Fit to the old size", isOn: $matchSize)
                allPagesToggle
            } else {
                Text("Swap “\(node.name)” with…").font(.headline)
                Text("Keeps the position and the parameter binding.").font(.caption).foregroundStyle(.secondary)
                Toggle(isOn: $matchSize) {
                    Text("Fit to the old size (\(Int(node.rect.width)) × \(Int(node.rect.height)))")
                }
                .help("Scales the new component, artwork included, to the largest size that fits where the old one was. Components built from shared definitions keep their own size.")
                if swappableTop { allPagesToggle }
            }
            ChipPicker(options: Source.allCases.map { ($0, $0.rawValue) }, selection: $source)
                    .help("Choose widgets from the Studio library or from your saved components")

            if source == .studio {
                Picker("Category", selection: $category) {
                    ForEach(LibraryCategory.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                        .help("Filter the library by kind of widget")
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    switch source {
                    case .studio:
                        ForEach(ComponentLibrary.items(in: category)) { item in
                            LibraryCard(item: item, theme: model.theme) {
                                if everywhere { model.swapEverywhere(node, with: item) }
                                else if allPages { model.swapAllPages(like: node, with: item, matchSize: matchSize) }
                                else if batch.count > 1 { model.swapAll(batch, with: item, matchSize: matchSize) }
                                else { model.swap(node, with: item, matchSize: matchSize) }
                                dismiss()
                            }
                        }
                    case .mine:
                        ForEach(model.components.components) { component in
                            SavedComponentCard(component: component, store: model.components, theme: model.theme) {
                                if everywhere { model.swapEverywhere(node, with: component) }
                                else if allPages { model.swapAllPages(like: node, with: component, matchSize: matchSize) }
                                else if batch.count > 1 { model.swapAll(batch, with: component, matchSize: matchSize) }
                                else { model.swap(node, with: component, matchSize: matchSize) }
                                dismiss()
                            }
                        }
                    }
                }
                if source == .mine, model.components.components.isEmpty {
                    Text("Nothing saved yet. Save widgets from the Library tab first.")
                        .font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                }
            }
            .frame(width: 400, height: 340)
        }
        .padding(14)
    }
}

// MARK: - Section box

struct SectionBox<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}
