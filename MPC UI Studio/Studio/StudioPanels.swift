//
//  StudioPanels.swift
//  MPC UI Studio
//
//  The left-hand panels of the Studio: pages (tabs), layers (paint order)
//  and the live design issues list.
//

import SwiftUI

// MARK: - Pages

struct PagesPanel: View {
    let skin: SkinDocument
    @State private var renaming: Int?
    @State private var newName = ""
    @State private var deleting: SkinTab?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Pages").font(.headline)
                Spacer()
                PopoverMenu(title: "Add page", systemImage: "plus") { close in
                    PopoverMenuItem(title: "New page") { close(); skin.addTab(named: "Page \(skin.tabs.count + 1)") }
                        .disabled(!skin.canAddPage || skin.pageGroups.count >= TabKey.maxFunctionKeys)
                    Divider().padding(.vertical, 3)
                    PopoverMenuHeading(title: "New sub-page under")
                    ForEach(skin.pageGroups) { group in
                        PopoverMenuItem(title: "\(skin.keyLabel(of: group.pages[0])) · \(group.pages[0].name)") {
                            close(); skin.addSubPage(toFunctionKey: group.fn, named: "Sub \(group.pages.count + 1)")
                        }
                        .disabled(!skin.canAddSubPage(toFunctionKey: group.fn))
                    }
                }
                    .help("Add a page, or a sub-page under a page (press the page's key again on the MPC to reach it)")
                    .disabled(!skin.canAddPage)
            }
            // Every page is listed; the list only scrolls when the window is too short for all of them.
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(skin.tabs) { tab in
                        pageRow(tab)
                    }
                }
            }
            // Sized to the rows so all pages show; shrinks (and scrolls) only when the window is too short.
            .frame(maxHeight: CGFloat(skin.tabs.count) * 34 + 4)
        }
        .layoutPriority(1)
        .confirmationDialog(deleting.map { "Delete \(skin.keyLabel(of: $0)) · \($0.name)?" } ?? "",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Page", role: .destructive) {
                if let tab = deleting { skin.deletePage(tab) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("Its controls and its Q-Links go with it. Edit → Undo brings it back.")
        }
    }

    /// Asks first when the page still has something on it; an empty page goes straight away.
    private func delete(_ tab: SkinTab) {
        if tab.nodes.allSatisfy(\.isGroupOutline) { skin.deletePage(tab) } else { deleting = tab }
    }

    private func pageRow(_ tab: SkinTab) -> some View {
        let selected = tab.index == skin.currentTabIndex
        return HStack(spacing: 8) {
            Text(skin.keyLabel(of: tab))
                .font(.system(.caption2, design: .monospaced).weight(.bold))
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            if renaming == tab.index {
                TextField("Name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { skin.setTabName(newName, tab: tab); renaming = nil }
            } else {
                Text(tab.name).lineLimit(1)
            }
            Spacer()
            Text("\(tab.nodes.filter { !$0.isContainer }.count)").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.leading, tab.fnKeySubIndex > 0 ? 16 : 0)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(selected ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onTapGesture { skin.currentTabIndex = tab.index; skin.selection = [] }
        .contextMenu { pageMenu(tab) }
    }

    @ViewBuilder
    private func pageMenu(_ tab: SkinTab) -> some View {
        Button("Rename") { newName = tab.name; renaming = tab.index }
        Divider()
        Button("Add sub-page") { skin.addSubPage(toFunctionKey: tab.fnKeyIndex, named: "Sub \(skin.tabKeys.filter { $0.fn == tab.fnKeyIndex }.count + 1)") }
            .disabled(!skin.canAddSubPage(toFunctionKey: tab.fnKeyIndex))
        Button("Move up") { skin.movePage(tab, by: -1) }.disabled(!skin.canMovePage(tab, by: -1))
        Button("Move down") { skin.movePage(tab, by: 1) }.disabled(!skin.canMovePage(tab, by: 1))
        Divider()
        if tab.fnKeySubIndex > 0 {
            Button("Make main page") { skin.makeMainPage(tab) }.disabled(!skin.canMakeMainPage(tab))
        }
        Menu(tab.fnKeySubIndex == 0 && skin.tabKeys.filter { $0.fn == tab.fnKeyIndex }.count > 1 ? "Move with its sub-pages under" : "Make sub-page of") {
            ForEach(skin.pageGroups.filter { $0.fn != tab.fnKeyIndex }) { group in
                Button("\(skin.keyLabel(of: group.pages[0])) · \(group.pages[0].name)") { skin.move(tab, underFunctionKey: group.fn) }
                    .disabled(!skin.canMove(tab, underFunctionKey: group.fn))
            }
        }
        .disabled(skin.pageGroups.count < 2)
        Divider()
        Button("Delete Page…", role: .destructive) { delete(tab) }
            .disabled(!skin.canDeletePage(tab))
    }
}

// MARK: - Components

/// The widgets and components of the current page, grouped, so a page can be read at a glance.
struct ComponentsPanel: View {
    let skin: SkinDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let tab = skin.currentTab {
                let components = tab.nodes.filter { $0.isContainer }
                let widgets = tab.nodes.filter { !$0.isContainer && $0.depth == 0 }
                Text("On this page").font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        section("Components", count: components.count, nodes: components)
                        section("Widgets", count: widgets.count, nodes: widgets)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func section(_ title: String, count: Int, nodes: [SceneNode]) -> some View {
        Text("\(title) · \(count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
        ForEach(nodes) { node in
            let selected = skin.selection.contains(node.id)
            HStack(spacing: 7) {
                Image(systemName: node.category.symbol).frame(width: 18)
                    .foregroundStyle(node.isContainer ? Color.accentColor : .secondary)
                Text(node.name).lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(selected ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .onTapGesture { skin.selection = [node.id] }
            .help(node.name)
        }
    }
}

// MARK: - Layers

struct LayersPanel: View {
    let skin: SkinDocument
    @State private var sort = LayerSort.paintOrder
    @AppStorage("layersAllPages") private var allPages = false

    /// How the list is ordered. Only the list changes, never the paint order of the skin.
    enum LayerSort: String, CaseIterable, Identifiable {
        case paintOrder = "Order", name = "Name", parameter = "Param"
        var id: String { rawValue }
    }

    /// Topmost layer first, like a design tool; or by name; or by parameter number (widgets without one last).
    private func ordered(_ nodes: [SceneNode]) -> [SceneNode] {
        let top = Array(nodes.reversed())
        switch sort {
        case .paintOrder:
            return top
        case .name:
            return top.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .parameter:
            func index(_ node: SceneNode) -> Int { node.handle.flatMap(ParameterTable.parameterIndex(of:)) ?? Int.max }
            return top.enumerated().sorted { a, b in
                let (x, y) = (index(a.element), index(b.element))
                return x == y ? a.offset < b.offset : x < y
            }.map(\.element)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Layers").font(.headline)
                Spacer()
                Group {
                    Button { reorder(+1) } label: { Image(systemName: "square.2.layers.3d.top.filled") }.help("Bring forward")
                    Button { reorder(-1) } label: { Image(systemName: "square.2.layers.3d.bottom.filled") }.help("Send backward")
                    Button { skin.duplicate(ids: skin.selection) } label: { Image(systemName: "plus.square.on.square") }.help("Duplicate (⌘D)")
                    Button(role: .destructive) { skin.delete(ids: skin.selection) } label: { Image(systemName: "trash") }.help("Delete")
                }
                .buttonStyle(.borderless)
                .disabled(skin.selection.isEmpty || !skin.isEditable)
                // Hiding only changes the canvas, so it also works on a generated, read-only skin.
                Button { skin.toggleHidden(ids: skin.selection) } label: { Image(systemName: "eye.slash") }
                    .buttonStyle(.borderless)
                    .disabled(skin.selection.isEmpty)
                    .help("Hide the selected layers on the canvas for now. The skin is not changed")
                Button { skin.showAllLayers() } label: { Image(systemName: "eye") }
                    .buttonStyle(.borderless)
                    .disabled(skin.hiddenIDs.isEmpty)
                    .help("Show every hidden layer again")
            }
            Picker("Show", selection: $allPages) {
                Text("This page").tag(false)
                Text("All pages").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("The layers of this page, or the components of every page, to bring some of them here")
            if !allPages {
                Picker("Sort layers", selection: $sort) {
                    ForEach(LayerSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("Sort the list by paint order, by name or by parameter number")
            }
            if allPages {
                AllPagesLayers(skin: skin)
            } else if let tab = skin.currentTab {
                List(selection: Binding(get: { skin.selection }, set: { skin.selection = skin.selection(after: $0, from: skin.selection) })) {
                    ForEach(ordered(tab.nodes)) { node in
                        row(node).tag(node.id)
                            .help("\(node.name) · \(node.type)")
                            .contextMenu {
                                if node.depth == 0, !node.isImported {
                                    Button("Select All Like This") { skin.selectAllLike(node) }
                                    Button("Select All of This Exact Type") { skin.selectAllLike(node, sameTypeOnly: true) }
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 200)
                .onDeleteCommand {
                    if skin.isEditable, !skin.selection.isEmpty { skin.delete(ids: skin.selection) }
                }
            }
        }
    }

    private func reorder(_ step: Int) {
        guard skin.selection.count == 1, let id = skin.selection.first else { return }
        skin.reorder(id: id, by: step)
    }

    private func row(_ node: SceneNode) -> some View {
        HStack(spacing: 7) {
            Color.clear.frame(width: CGFloat(node.depth) * 12, height: 1)
            Image(systemName: node.category.symbol)
                .frame(width: 18)
                .foregroundStyle(node.isContainer ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(node.name).lineLimit(1)
                Text(node.isContainer ? "component · \(node.type)" : node.type)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let handle = node.handle, let index = ParameterTable.parameterIndex(of: handle) {
                Text("P\(index)")
                    .font(.system(.caption2, design: .monospaced))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            }
            if node.sharedDefinition != nil && node.depth > 0 {
                Image(systemName: "link").font(.caption2).foregroundStyle(.orange).help("Part of a shared component: edits affect every use")
            }
            if let state = skin.stateLabel(of: node) {
                Text(state)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                    .help("Shows on the MPC only in this state")
            }
            let hidden = skin.isHiddenByHand(node)
            Button { skin.toggleHidden(ids: [node.id]) } label: {
                Image(systemName: hidden ? "eye.slash" : "eye").frame(width: 18)
                    .foregroundStyle(hidden ? Color.orange : Color.secondary.opacity(0.6))
            }
            .buttonStyle(.borderless)
            .help(hidden ? "Show this layer on the canvas" : "Hide this layer on the canvas for now")
            .accessibilityLabel(hidden ? "Show layer" : "Hide layer")
        }
        .opacity(skin.isHidden(node) ? 0.5 : 1)
    }
}

// MARK: - Issues

struct IssuesPanel: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    @State private var confirmRemoveUnconfirmed = false
    /// The checks of the page on screen. Linting reads picture files, so it runs when the skin, the page or the
    /// stage limits change, not on every redraw of the panel.
    @State private var issues: [LintIssue] = []

    /// Everything the checks depend on.
    private struct LintInputs: Equatable {
        var revision: Int
        var page: Int
        var stage: StageReadability
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Design checks").font(.headline)
                Spacer()
                if issues.isEmpty {
                    Label("All clear", systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(.green)
                } else {
                    Text("\(issues.count)").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.25), in: Capsule())
                }
            }
            if !skin.file.isDesktop { stageBox }
            Button {
                model.fixAllIssues()
            } label: { Label("Fix all pages to SDK values", systemImage: "checkmark.seal").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .disabled(!skin.isEditable)
                .help("Fixes every page at once: text size and contrast, touch targets of at least 48 px, widgets outside the tab, radio captions over three characters, switch segments spread evenly in their slot, and pictures resized to their widget. One undo step")
            unconfirmedBox
            if issues.contains(where: \.isCardLayout) {
                Button(action: layOutCards) {
                    Label("Lay out cards by the SDK rules", systemImage: "rectangle.inset.filled").frame(maxWidth: .infinity)
                }
                    .buttonStyle(.bordered)
                    .disabled(!skin.isEditable)
                    .help("Lays out again the cards whose parts reach outside them or overlap: every part at least 4 px inside its card, knobs and faders placed like the SDK's own cards. Every use of a card design changes with it. One undo step")
            }
            ForEach(issues) { issue in
                Button {
                    if let id = issue.nodeID { skin.selection = [id] }
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: symbol(issue.severity)).foregroundStyle(colour(issue.severity))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.message).font(.callout).multilineTextAlignment(.leading)
                            if let fix = issue.fix { Text(fix).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Select the widget this message is about")
            }
        }
        .task(id: LintInputs(revision: skin.revision, page: skin.currentTabIndex, stage: model.stage)) { lint() }
    }

    private func layOutCards() { model.layOutCardsOnPage() }

    private func lint() {
        issues = skin.currentTab.map {
            SkinLinter.lint(tab: $0, folder: skin.folder, file: skin.file, stage: model.stage, params: skin.params)
        } ?? []
    }

    /// Offered when the skin uses widgets the SDK lists as less tested: if the MPC cannot read one,
    /// the whole file is rejected and every page stays black.
    @ViewBuilder private var unconfirmedBox: some View {
        let count = model.unconfirmedWidgetCount(in: skin)
        if count > 0 {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(count) widget\(count == 1 ? "" : "s") the MPC may not read", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                Text("Envelope, XYPad, Meter, Plotter, HaloDisplay, Indicator, Path, ComboBox and Separator are listed as less tested by the SDK. If the MPC cannot read just one, it rejects the whole TUI.json: all pages black, no response.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(role: .destructive) { confirmRemoveUnconfirmed = true } label: {
                    Label("Remove unconfirmed widgets…", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!skin.isEditable)
                .help("Deletes these widgets (with the group each sits in) from every page. One undo step")
            }
            .padding(10)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
            .confirmationDialog("Remove widgets the MPC may not read?", isPresented: $confirmRemoveUnconfirmed, titleVisibility: .visible) {
                Button("Remove \(count)", role: .destructive) { model.removeUnconfirmedWidgets() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They are deleted from every page together with the group each one sits in. Undo (⌘Z) brings them back.")
            }
        }
    }

    /// The stage-readability limits, with a one-click fix for everything below them.
    private var stageBox: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            Label("Readable on stage", systemImage: "theatermasks").font(.subheadline.weight(.semibold))
            Stepper(value: $model.stage.minTextPixels, in: StageReadability.textRange, step: 2) {
                Text("Smallest text: \(Int(model.stage.minTextPixels)) px").monospacedDigit()
            }
            Picker("Contrast", selection: $model.stage.minContrast) {
                Text("4.5 : 1 (standard)").tag(4.5)
                Text("7 : 1 (high)").tag(7.0)
            }
                    .help("Contrast ratio text must reach on the touch screen. 7:1 is easiest to read on a dark stage")
            Button {
                model.fixStageReadability()
            } label: { Label("Fix stage readability", systemImage: "wand.and.stars").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
                .disabled(!skin.isEditable)
                .help("Raises small labels to your minimum size (their boxes grow with them, inside the Q-Link row) and brightens low-contrast text using the theme's colours. One undo step.")
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func symbol(_ s: LintIssue.Severity) -> String {
        switch s { case .error: "xmark.octagon.fill"; case .warning: "exclamationmark.triangle.fill"; case .info: "info.circle.fill" }
    }
    private func colour(_ s: LintIssue.Severity) -> Color {
        switch s { case .error: .red; case .warning: .orange; case .info: .blue }
    }
}
