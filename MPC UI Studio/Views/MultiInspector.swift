//
//  MultiInspector.swift
//  MPC UI Studio
//
//  The Inspector for several widgets: swap, align, distribute and scale them together.
//

import SwiftUI

struct MultiInspector: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let nodes: [SceneNode]
    @State private var showScale = false
    @State private var showSwapAll = false
    @State private var showSwapOne = false
    @State private var percent = 100.0
    @State private var paging = false
    @State private var rowsPerPage = 4
    @State private var pageParameter = 0
    @State private var creating = false
    @State private var componentName = ""

    var body: some View {
        let union = nodes.map(\.rect).reduce(nodes[0].rect) { $0.union($1) }
        let components = skin.componentTops(of: nodes)
        SectionBox(title(components)) {
            // A whole component (its parts selected together) gets the same actions as a single widget.
            if components.count == 1, let component = components.first, !component.isImported {
                Button { showSwapOne = true } label: { Label("Swap component…", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(.bordered)
                    .help("Replace this component with one from the Library or My Components. It keeps its parameter and place")
                    .popover(isPresented: $showSwapOne, arrowEdge: .leading) {
                        SwapPopover(skin: skin, node: component, dismiss: { showSwapOne = false })
                    }
            }
            createComponentButton
            if components.count > 1 { pagedListButton(components) }
            if !components.isEmpty {
                Button(action: fitToSlots) {
                    Label(components.count == 1 ? "Fit component to slot" : "Fit \(components.count) components to their slots",
                          systemImage: "rectangle.center.inset.filled")
                }
                .buttonStyle(.bordered)
                .help("Shrink each component to its slot (or the block of slots it covers) if it is larger, then centre it there")
            }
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

    private var createComponentButton: some View {
        let problem = model.createComponentProblem(for: nodes)
        return Button { componentName = ""; creating = true } label: { Label("Create component…", systemImage: "rectangle.3.group") }
            .buttonStyle(.bordered)
            .disabled(problem != nil)
            .help(problem ?? "Make these widgets one component of your own, for example a button with its value. Then duplicate it and rename the copies")
            .popover(isPresented: $creating, arrowEdge: .leading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Create component").font(.headline)
                    Text("The selected widgets become one component. Duplicate it afterwards and give each copy its own name and parameter. They share one design.")
                        .font(.caption).foregroundStyle(.secondary).frame(width: 280, alignment: .leading)
                    TextField("Name, for example B1", text: $componentName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(create)
                    HStack {
                        Spacer()
                        Button("Cancel", role: .cancel) { creating = false }
                        Button("Create", action: create)
                            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                            .disabled(componentName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(14)
            }
    }

    private func pagedListButton(_ components: [SceneNode]) -> some View {
        let choices = skin.params.parameters.filter { $0.isChoice || $0.kind == .bool }
        return Button {
            rowsPerPage = max(1, min(rowsPerPage, components.count - 1))
            if !choices.contains(where: { $0.index == pageParameter }), let first = choices.first { pageParameter = first.index }
            paging = true
        } label: { Label("Make paged list…", systemImage: "list.number") }
            .buttonStyle(.bordered)
            .help("Spread these components over pages that share the same places, shown one page at a time by a choice parameter")
            .popover(isPresented: $paging, arrowEdge: .leading) {
                let pages = (components.count + rowsPerPage - 1) / max(rowsPerPage, 1)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Paged list").font(.headline)
                    Text("The first rows keep their places. The next rows are moved onto the same places, and each page is shown only while the page parameter has its number. The plugin changes that parameter, for example with previous and next buttons.")
                        .font(.caption).foregroundStyle(.secondary).frame(width: 300, alignment: .leading)
                    if choices.isEmpty {
                        Label("This plugin has no choice parameter to use as the page number.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.orange)
                    } else {
                        Picker("Page parameter", selection: $pageParameter) {
                            ForEach(choices) { Text("\($0.index) · \($0.name)").tag($0.index) }
                        }
                        Stepper("Rows per page: \(rowsPerPage)", value: $rowsPerPage, in: 1...max(1, components.count - 1))
                        let have = skin.params.parameter(at: pageParameter)?.choices.count ?? 0
                        Text("\(components.count) rows make \(pages) pages.")
                            .font(.callout)
                        if have > 0, have < pages {
                            Label("The parameter only has \(have) values; the plugin needs \(pages).", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Cancel", role: .cancel) { paging = false }
                        Button("Make list") {
                            paging = false
                            model.makePagedList(of: components, rowsPerPage: rowsPerPage, pageParameter: pageParameter)
                        }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(choices.isEmpty)
                    }
                }
                .padding(14)
            }
    }

    private func create() {
        guard !componentName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        creating = false
        if let id = model.createComponent(named: componentName, from: nodes) { skin.selection = [id] }
    }

    /// "Interval 2 (5 parts)" for one component, else how many controls and components are selected.
    private func title(_ components: [SceneNode]) -> String {
        if components.count == 1, let only = components.first { return "\(only.name) (\(nodes.count) parts)" }
        return "\(nodes.count) controls selected" + (components.count > 1 ? " in \(components.count) components" : "")
    }

    private func fitToSlots() {
        model.fitToSlots(skin.componentTops(of: nodes))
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
