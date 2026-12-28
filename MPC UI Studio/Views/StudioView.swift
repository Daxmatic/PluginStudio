//
//  StudioView.swift
//  MPC UI Studio
//
//  The UI design studio: pages and layers on the left, the canvas in the
//  middle, inspector / library / checks on the right.
//

import SwiftUI

struct StudioView: View {
    @Environment(AppModel.self) private var model
    @State private var zoom: CGFloat = 0.8
    @State private var showQLinks = true
    @State private var showSidebarZone = false
    /// Play mode: operate knobs, sliders and buttons instead of editing them.
    @State private var playing = false
    @State private var confirmCustomize = false
    @State private var confirmGoBack = false
    @State private var playState = PlayState()
    @State private var rightTab: RightTab
    @State private var showInspector = true
    @State private var canvasSize: CGSize = .zero
    /// Set once you zoom by hand; until then the page is fitted to the window whenever the window changes.
    @State private var zoomedByHand = false

    init(initialTab: RightTab = .inspector) {
        _rightTab = State(initialValue: initialTab)
    }

    /// Zoom that shows the whole 1280 × 628 tab in the available space.
    private func fit() {
        guard canvasSize.width > 200, canvasSize.height > 200 else { return }
        let area = model.skin?.currentTab?.canvas ?? MPCScreen.tabArea
        let z = min((canvasSize.width - 100) / area.width, (canvasSize.height - 100) / area.height)
        zoom = max(0.3, min(2.5, (z * 20).rounded(.down) / 20))
    }

    private func zoomBy(_ step: CGFloat) {
        zoomedByHand = true
        zoom = max(0.3, min(2.5, zoom + step))
    }

    enum RightTab: String, CaseIterable, Identifiable {
        case inspector = "Inspector", library = "Library", qlinks = "Q-Links", params = "Params", checks = "Checks"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .inspector: "slider.horizontal.below.rectangle"
            case .library: "square.grid.2x2"
            case .qlinks: "dial.medium"
            case .params: "list.bullet.rectangle"
            case .checks: "checkmark.shield"
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.skin == nil && model.layout == nil {
                EmptyStudio()
            } else if model.studioMode == .layout, let layout = model.layout {
                VStack(spacing: 0) {
                    if model.uiSource == .handWritten { skinsInUseBanner }
                    LayoutEditorView(layout: layout)
                }
            } else if let skin = model.skin {
                editor(skin)
            } else if let layout = model.layout {
                LayoutEditorView(layout: layout)
            }
        }
        .navigationTitle(model.projectURL.map { "Studio — \($0.lastPathComponent)" } ?? "Studio")
        .focusedSceneValue(\.studioActions, StudioActions(
            isPlaying: playing,
            zoomIn: { zoomBy(0.1) },
            zoomOut: { zoomBy(-0.1) },
            fit: { zoomedByHand = false; fit() },
            togglePlay: { playing.toggle() },
            resetValues: { playState.reset() },
            showPanel: { rightTab = $0 }))
        .toolbar {
            // Both editors are available when a project has a ui.json and a skin.
            if model.layout != nil, model.skin != nil {
                ToolbarItem(placement: .principal) {
                    Picker("Editor", selection: Binding(get: { model.studioMode }, set: { model.setStudioMode($0) })) {
                        Text("Plugin UI").tag(StudioMode.skin)
                        Text("Project ui.json").tag(StudioMode.layout)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                    .help("Plugin UI: the UI the plugin has on the MPC (the last build, or skins/). Styles apply here. Project ui.json: the plugin folder's own layout file, which the next build turns into a UI.")
                }
            }
        }
    }

    // MARK: One project: where the UI comes from

    /// Shown over the read-only preview of the UI the SDK generated from ui.json.
    private var generatedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock")
            if model.pluginProject != nil {
                Text("This is the UI generated from ui.json, so it can't be edited here. Edit ui.json in Layout, or customize it as a skin to design every widget.")
                Spacer()
                Button("Customize as skin…") { confirmCustomize = true }
                    .help("Copy this UI into the project's skins/ folder and edit it here. Builds then use it instead of ui.json")
            } else {
                Text("Read-only preview of generated output. Edit ui.json or the skins folder instead.")
                Spacer()
            }
        }
        .font(.callout).padding(8).frame(maxWidth: .infinity).background(.orange.opacity(0.18))
        .confirmationDialog("Customize the UI as a skin?", isPresented: $confirmCustomize, titleVisibility: .visible) {
            Button("Customize as skin") { model.customizeGeneratedUI() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The generated UI is copied into the project's skins/ folder. From then on builds use skins/ and ignore ui.json. You can go back to ui.json at any time; your skin is kept, not deleted.")
        }
    }

    /// Shown above the ui.json editor while a skins/ folder makes the build ignore ui.json.
    private var skinsInUseBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
            Text("The build currently uses the skins/ folder, not ui.json. Changes here only take effect after you go back to ui.json.")
            Spacer()
            Button("Use ui.json again…") { confirmGoBack = true }
                .help("Put skins/ away so builds generate the UI from ui.json again")
        }
        .font(.callout).padding(8).frame(maxWidth: .infinity).background(.blue.opacity(0.15))
        .confirmationDialog("Build from ui.json again?", isPresented: $confirmGoBack, titleVisibility: .visible) {
            Button("Use ui.json") { model.useGeneratedUIAgain() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("skins/ is renamed (not deleted), so the next build generates the UI from ui.json. Your skin edits are kept in the renamed folder.")
        }
    }

    // MARK: Editor

    private func editor(_ skin: SkinDocument) -> some View {
        HStack(spacing: 0) {
            // Left: pages with the page's components, then the layers of the page.
            VStack(alignment: .leading, spacing: 12) {
                PagesPanel(skin: skin)
                Divider()
                ComponentsPanel(skin: skin)
            }
            .padding(12)
            .frame(width: 230)
            .background(.background.secondary.opacity(0.5))

            Divider()

            LayersPanel(skin: skin)
                .padding(12)
                .frame(width: 240)
                .background(.background.secondary.opacity(0.5))

            Divider()

            // Centre: canvas
            VStack(spacing: 0) {
                if !skin.isEditable {
                    generatedBanner
                }
                CanvasView(skin: skin, zoom: zoom, showQLinkBounds: showQLinks, showSidebarZone: showSidebarZone,
                           play: playing ? playState : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
                        // Refit only on a real resize: scroll bars appearing or disappearing change the size by
                        // about 15 px, and refitting on that would flip the zoom back and forth for ever.
                        guard abs(size.width - canvasSize.width) > 24 || abs(size.height - canvasSize.height) > 24 else { return }
                        canvasSize = size
                        if !zoomedByHand { fit() }
                    }
                statusBar(skin)
            }
            .frame(minWidth: 420, maxWidth: .infinity)
        }
        // Right: inspector / library / checks, as a system inspector so it sizes and resizes with the window.
        .inspector(isPresented: $showInspector) {
            VStack(spacing: 0) {
                // Tab names stay readable: the tabs wrap onto a second row when they don't fit one.
                WrappingTabs(spacing: 4) {
                    ForEach(RightTab.allCases) { tab in
                        Button { rightTab = tab } label: {
                            Label(tab.rawValue, systemImage: tab.symbol)
                                .lineLimit(1)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(rightTab == tab ? Color.accentColor.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(rightTab == tab ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.25)))
                                .contentShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .help(tab.rawValue)
                    }
                }
                .padding(10)
                Divider()
                switch rightTab {
                case .inspector: InspectorView(skin: skin)
                case .library: LibraryView(skin: skin)
                case .qlinks: QLinksPanel(skin: skin)
                case .params: ParamsPanel(skin: skin, playState: playState, playing: $playing)
                case .checks: ScrollView { IssuesPanel(skin: skin).padding(14) }
                }
            }
            .inspectorColumnWidth(min: 320, ideal: 360, max: 560)
        }
        .toolbar { toolbar(skin) }
        .onChange(of: skin.currentTabIndex) { if !zoomedByHand { fit() } }
        .onChange(of: skin.selection) { _, new in
            // Selecting something on the canvas should show its properties.
            if !new.isEmpty, rightTab == .checks { rightTab = .inspector }
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ skin: SkinDocument) -> some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.chooseAndOpenProject() } label: { Label("Open", systemImage: "folder") }
                .help("Open a plugin project or skin folder (⌘O)")
            Button { model.saveSkin() } label: { Label("Save", systemImage: "square.and.arrow.down") }
                .help("Save the skin (⌘S)")
                .disabled(!skin.isDirty)
            // Switch between the touch UI and the desktop layouts the project has.
            let files = model.availableSkinFiles
            if files.count > 1 {
                Picker("Layout file", selection: Binding(get: { skin.file }, set: { model.openSkinFile($0) })) {
                    ForEach(files) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .help("Edit the touch UI or a desktop layout")
            }
            if model.projectURL != nil, !model.missingDesktopLayouts.isEmpty {
                Menu {
                    ForEach(model.missingDesktopLayouts) { kind in
                        Button { model.createDesktopLayout(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                    }
                } label: { Label("New desktop layout", systemImage: "plus.rectangle.on.rectangle") }
                .help("Add an empty desktop layout (GUI.json, GUI-Popout.json or GUI-ProgramEdit.json)")
            }
        }
        ToolbarItemGroup {
            Button { skin.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.disabled(!skin.canUndo)
                .help("Undo the last change (⌘Z)")
            Button { skin.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }.disabled(!skin.canRedo)
                .help("Redo the change you undid (⇧⌘Z)")
            if model.pluginProject != nil {
                Divider()
                Button { model.buildOpenProject() } label: { Label("Build", systemImage: "hammer") }
                    .help("Save, then build and test this project, so you can deploy it from the Build screen")
                if model.uiSource == .handWritten, model.layout != nil {
                    Button { confirmGoBack = true } label: { Label("Use ui.json", systemImage: "rectangle.grid.3x2") }
                        .help("Build from ui.json again instead of the skins/ folder you edit here")
                }
            }
            Divider()
            Toggle(isOn: $playing) { Label("Play", systemImage: "play.circle") }
                .help("Try the controls: drag knobs and sliders, click buttons. No sound, and not the MPC's real drag feel.")
            if playing {
                Button { playState.reset() } label: { Label("Reset values", systemImage: "arrow.counterclockwise") }
                    .help("Put every control back to its default")
            }
            Divider()
            if !skin.file.isDesktop {
                Toggle(isOn: $showQLinks) { Label("Q-Link groups", systemImage: "rectangle.dashed") }
                    .help("Show the areas the four Q-Link knobs of each row control")
                Toggle(isOn: $showSidebarZone) { Label("Sidebar zone", systemImage: "sidebar.right") }
                    .help("Shade the strip on the right that the hardware sidebar can cover")
            }
            Divider()
            Toggle(isOn: $showInspector) { Label("Panel", systemImage: "sidebar.trailing") }
                .help("Show or hide the right-hand panel")
            Button { zoomBy(-0.1) } label: { Label("Zoom out", systemImage: "minus.magnifyingglass") }
                .help("Zoom out (⌘−)")
            Text("\(Int(zoom * 100))%").monospacedDigit().frame(width: 44)
            Button { zoomBy(0.1) } label: { Label("Zoom in", systemImage: "plus.magnifyingglass") }
                .help("Zoom in (⌘+)")
            Button { zoomedByHand = false; fit() } label: { Label("Fit to window", systemImage: "arrow.up.left.and.down.right.magnifyingglass") }
                .help("Fit the whole page in the window (⌘0)")
        }
    }

    private func statusBar(_ skin: SkinDocument) -> some View {
        HStack(spacing: 14) {
            if let tab = skin.currentTab {
                let size = "\(Int(tab.canvas.width)) × \(Int(tab.canvas.height))"
                Text(skin.file.isDesktop
                     ? "\(tab.name) — \(size) design px at \(tab.scale.formatted())× = \(Int(tab.canvas.width * tab.scale)) × \(Int(tab.canvas.height * tab.scale)) on screen"
                     : "\(tab.name) — \(size)")
                    .foregroundStyle(.secondary)
            }
            if let node = skin.selectedNodes.first, skin.selection.count == 1 {
                Text("\(node.name): \(Int(node.rect.minX)), \(Int(node.rect.minY)) · \(Int(node.rect.width)) × \(Int(node.rect.height))")
                    .monospacedDigit()
            } else if skin.selection.count > 1 {
                Text("\(skin.selection.count) selected")
            }
            Spacer()
            if let message = model.statusMessage { Text(message).foregroundStyle(.secondary).lineLimit(1) }
            if skin.isDirty { Label("Unsaved", systemImage: "circle.fill").foregroundStyle(.orange).labelStyle(.titleAndIcon) }
        }
        .font(.caption)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.bar)
    }
}

// MARK: - Empty state

private struct EmptyStudio: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let projects = model.listProjects()
        ScrollView {
            VStack(spacing: 24) {
                Image("WelcomeArt")
                    .resizable().frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 26))
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                    .accessibilityHidden(true)
                Text("UI Design Studio").font(.largeTitle.bold())
                Text("Open a plugin project or any skin folder. Existing skins such as AIR Fabric Select open as they are, widgets, images and all.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 520)
                Button { model.chooseAndOpenProject() } label: { Label("Open Project or Skin Folder…", systemImage: "folder") }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .help("Choose a plugin project or a finished skin folder to edit")
                Button { openWindow(id: HelpView.windowID, value: HelpTopic.tutorial.id) } label: { Label("Quick-Start Tutorial", systemImage: "book") }
                    .buttonStyle(.link)
                    .help("Open the step-by-step tutorial")

                if !projects.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your plugin projects").font(.headline)
                        ForEach(projects, id: \.self) { url in
                            HStack {
                                Image(systemName: "shippingbox")
                                Text(url.lastPathComponent)
                                Spacer()
                                Button("Open") { model.openProject(url) }
                                    .help("Open this project in the Studio")
                            }
                            .padding(10)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .frame(maxWidth: 520)
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
    }
}


/// Lays its children out left to right and starts a new row when the next one doesn't fit, so tab names
/// are never cut off or shrunk to icons.
struct WrappingTabs: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [(index: Int, size: CGSize)] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].items.isEmpty ? 0 : spacing
            if rows[rows.count - 1].width + extra + size.width > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            let gap = rows[rows.count - 1].items.isEmpty ? 0 : spacing
            rows[rows.count - 1].items.append((index, size))
            rows[rows.count - 1].width += gap + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}


/// A choice shown as buttons that wrap onto a second row when the panel is narrow, so every name stays
/// readable (a segmented picker would clip the last one).
struct ChipPicker<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        WrappingTabs(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                Button { selection = option.value } label: {
                    Text(option.title)
                        .lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(selection == option.value ? Color.accentColor.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selection == option.value ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.25)))
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
