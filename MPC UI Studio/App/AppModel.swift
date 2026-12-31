//
//  AppModel.swift
//  MPC UI Studio
//
//  Top-level state shared by every screen.
//

import AppKit
import Foundation
import Observation

/// Which editor the Studio shows: the SDK's ui.json grid, or a free-form TUI.json skin.
enum StudioMode: String, CaseIterable, Identifiable {
    case layout = "Layout", skin = "Skin"
    var id: String { rawValue }
}

enum AppSection: String, CaseIterable, Identifiable {
    case setup = "Setup", agent = "Agent", studio = "Studio", build = "Build", midi = "MIDI"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .setup: "gearshape.2"
        case .agent: "sparkles"
        case .studio: "paintbrush.pointed"
        case .build: "hammer"
        case .midi: "pianokeys"
        }
    }
    /// Shown as a tooltip on the sidebar.
    var help: String {
        switch self {
        case .setup: "Check the tools and SDKs the app needs (⌘1)"
        case .agent: "Ask the AI agent to build or change a plugin (⌘2)"
        case .studio: "Design the plugin's screen, and try it in Play mode (⌘3)"
        case .build: "Build, test, validate and install the plugin (⌘4)"
        case .midi: "Map a MIDI controller to the MPC and generate its script (⌘5)"
        }
    }
}

@Observable
final class AppModel {

    var section: AppSection = .setup
    let toolchain: ToolchainConfig
    let agent: AgentSession
    let images = ImageCache()
    /// Widgets saved for reuse across skins.
    let components: ComponentStore
    /// Complete looks that can be applied to a page or the whole layout.
    let styles: StyleLibrary
    /// The MIDI controller project being edited (a controller script: .ini + .lua).
    let controllers = ControllerEditor()

    /// The plugin project or skin folder currently open.
    private(set) var projectURL: URL?
    /// Folders opened most recently, newest first (paths, kept between launches). See AppModel+Recent.
    var recentPaths: [String] = UserDefaults.standard.stringArray(forKey: RecentProjects.defaultsKey) ?? []
    private(set) var skin: SkinDocument?
    /// The SDK's ui.json for the open project, when it has one.
    private(set) var layout: LayoutDocument?
    var studioMode: StudioMode = .skin
    var theme: Theme = .glowOnNight
    /// The theme picked in the Library, before any colour edits; edits are measured against it.
    var themeBase: Theme = .glowOnNight
    /// The colour field open in the side panel, if any.
    var colourEdit: ColourEdit?
    /// Where the record of generated widgets is kept (tests point it elsewhere).
    @ObservationIgnored var originsRoot = AppSupport.directory.appending(path: "Origins", directoryHint: .isDirectory)
    @ObservationIgnored private var originStores: [URL: GeneratedOrigins] = [:]

    /// Minimum text size and contrast for the MPC's touch screen, remembered between launches.
    var stage: StageReadability = .load() {
        didSet { stage.save() }
    }
    var lastError: String?
    var statusMessage: String?
    /// Set by File > New Plugin…; the Agent screen opens its brief sheet and clears it.
    var newPluginRequested = false
    func requestNewPlugin() { newPluginRequested = true }

    /// `components` can be replaced with a store in another folder (tests use a throwaway one).
    init(components: ComponentStore = ComponentStore(), styles: StyleLibrary = StyleLibrary()) {
        self.components = components
        self.styles = styles
        let config = ToolchainConfig()
        toolchain = config
        agent = AgentSession(workingDirectory: config.projectsURL)
        build.beforeBuild = { [weak self] project in self?.cleanUpSkins(in: project) ?? [] }
        agent.onProjectChanged = { [weak self] folder in self?.agentChanged(folder) }
    }

    /// The toolchain is verified and the chosen agent engine can run (CLI found, or an API key stored).
    var isReadyForAgent: Bool {
        toolchain.isReadyForBuilding
            && (agent.settings.engine == .api ? agent.settings.hasAPIKey : toolchain.state(.claude).isOK)
    }

    // MARK: Start-up

    func bootstrap() async {
        seedBuiltInComponents()
        ensureStyleComboboxes()
        await toolchain.validateAll()
        agent.workingDirectory = toolchain.projectsURL
        if toolchain.isReadyForBuilding, section == .setup { section = .agent }
    }

    // MARK: Built-in components

    /// Put the combobox with slider in My Components once, so it can be inserted from there as well as from
    /// the Library. It is saved bound to parameter 1; inserting rebinds it.
    func seedBuiltInComponents() {
        let key = "seededComboSliderComponentV9"
        let name = "Combobox + slider"
        guard !UserDefaults.standard.bool(forKey: key),
              let item = ComponentLibrary.items.first(where: { $0.id == "combobox-slider" }) else { return }
        var options = LibraryOptions()
        options.parameter = 1
        guard let made = item.make(theme, options) else { return }
        // An earlier layout of this component may have been saved under the same name: replace it.
        for old in components.components where old.name == name || old.name == "Combobox ◀ ▶" { components.delete(old) }
        let temp = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-seed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let doc = SkinDocument.blank(in: temp)
        do {
            try AssetWriter.write(made.assets, into: doc.folder)
            doc.addComponent(made)
            doc.selection = Set((doc.currentTab?.nodes ?? []).filter { $0.depth == 0 }.map(\.id))
            _ = try components.save(name: name, from: doc, nodes: doc.selectedNodes)
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            // Not fatal: the Library entry is always there.
        }
    }

    // MARK: Projects

    /// Plugin project folders inside the configured projects folder.
    func listProjects() -> [URL] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: toolchain.projectsURL, includingPropertiesForKeys: [.isDirectoryKey],
                                                  options: [.skipsHiddenFiles])) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    func chooseAndOpenProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = toolchain.projectsURL
        panel.message = "Choose a plugin project or a skin folder (TUI.json or Plugin Skins)"
        panel.prompt = "Open"
        if panel.runModal() == .OK, let url = panel.url { openProject(url) }
    }

    /// Where the open project's touch UI comes from, so the Studio and the Build screen agree.
    private(set) var uiSource: PluginProject.UISource = .none
    /// True while the skin on screen is only the preview of the generated UI (read-only).
    var isShowingGeneratedPreview: Bool { skin != nil && skin?.isEditable == false }
    /// Build, test and deploy. Lives here so the Studio can start a build for the project it is editing.
    let build = BuildRunner()

    /// The open plugin project, if the open folder is one.
    var pluginProject: PluginProject? {
        guard let url = projectURL else { return nil }
        let project = PluginProject(root: url)
        return project.hasPluginManifest ? project : nil
    }

    /// Open an SDK project (ui.json + params.json), a skin folder (TUI.json), or a folder with both.
    /// Picking a project's build output opens the project itself: the output is rebuilt every time,
    /// so it is never the place to edit.
    /// `showStudio: false` loads the project without leaving the screen the user is on (the Agent screen after a run).
    func openProject(_ picked: URL, showStudio: Bool = true) {
        let url = PluginProject.resolveRoot(picked)
        let params = ParameterTable.discover(near: url)
        var opened: [String] = []
        var problems: [String] = []

        var newLayout: LayoutDocument?
        let uiURL = url.appending(path: "ui.json")
        if FileManager.default.fileExists(atPath: uiURL.path) {
            do {
                newLayout = try LayoutDocument.open(uiURL, params: params)
                opened.append("ui.json")
            } catch { problems.append("ui.json: \(error.localizedDescription)") }
        }

        var newSkin: SkinDocument?
        var source = PluginProject.UISource.handWritten
        do {
            newSkin = try SkinDocument.open(url)
            if let repaired = newSkin?.repairComboboxHandles(), repaired > 0 {
                opened.append("repaired \(repaired) control\(repaired == 1 ? "" : "s")")
            }
            opened.append("\(newSkin?.tabs.count ?? 0)-tab skin")
        } catch SkinError.notFound {
            // No skin of its own. A built project still has the generated UI: show it read-only.
            let project = PluginProject(root: url)
            source = project.hasUIJSON ? .generated : .none
            if let generated = project.generatedSkinFolder, let preview = try? SkinDocument.open(generated, isEditable: false) {
                newSkin = preview
                source = .generated
                opened.append("generated UI preview")
            }
        } catch { problems.append("TUI.json: \(error.localizedDescription)") }

        guard newLayout != nil || newSkin != nil else {
            lastError = problems.isEmpty ? "No ui.json or TUI.json found in \(url.lastPathComponent)." : problems.joined(separator: "\n")
            return
        }
        layout = newLayout
        skin = newSkin
        uiSource = newSkin == nil && newLayout != nil ? .generated : source
        // Open on the plugin's UI (what the MPC shows, where styles can be applied) when there is one;
        // the project's ui.json is one click away in the toolbar switch.
        studioMode = newSkin != nil ? .skin : (newLayout != nil ? .layout : .skin)
        projectURL = url
        noteRecent(url)
        build.project = PluginProject(root: url).hasPluginManifest ? url : nil
        images.invalidate()
        lastError = problems.isEmpty ? nil : problems.joined(separator: "\n")
        statusMessage = picked == url
            ? "Opened \(url.lastPathComponent): \(opened.joined(separator: ", "))"
            : "Opened the project \(url.lastPathComponent) (its build output is rebuilt, so it is not edited): \(opened.joined(separator: ", "))"
        agent.workingDirectory = url
        if showStudio { section = .studio }
    }

    /// A finished agent run changed `folder`: load it into the Studio, so the plugin that was just built is there when
    /// the user opens the Studio. The screen stays where it is. Unsaved edits in the Studio are never replaced.
    func agentChanged(_ folder: URL) {
        let url = PluginProject.resolveRoot(folder)
        if skin?.isDirty == true || layout?.isDirty == true {
            statusMessage = "The agent changed \(url.lastPathComponent), but the Studio has unsaved edits, so it was not reloaded. Save, then open it from the toolbar"
            return
        }
        let sameProject = projectURL.map { PluginProject.resolveRoot($0).standardizedFileURL.path } == url.standardizedFileURL.path
        let page = sameProject ? skin?.currentTabIndex : nil
        openProject(url, showStudio: false)
        if let page, let skin, skin.tabs.indices.contains(page) { skin.currentTabIndex = page }
        statusMessage = (sameProject ? "Reloaded " : "Opened ") + "\(url.lastPathComponent) in the Studio: the agent changed it"
    }

    // MARK: One project: edit, build, deploy

    /// Start editing the generated UI as a skin: copy it into skins/, which the build then uses
    /// instead of ui.json. Unsaved ui.json edits are saved first so nothing is lost.
    func customizeGeneratedUI() {
        guard let project = pluginProject else { return }
        do {
            if layout?.isDirty == true { try layout?.save() }
            try project.takeOverGeneratedSkin()
            openProject(project.root)
            statusMessage = "The UI is now edited in skins/. Builds use it instead of ui.json."
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Put skins/ away (renamed; the next build moves it to the Trash) so builds generate the UI from ui.json again.
    func useGeneratedUIAgain() {
        guard let project = pluginProject else { return }
        do {
            if skin?.isDirty == true { try skin?.save() }
            let away = try project.returnToGeneratedUI()
            openProject(project.root)
            statusMessage = "Builds use ui.json again. Your skin was renamed \(away.lastPathComponent); the next build moves it to the Trash."
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Switch between the plugin's UI and the project's ui.json. Going to the plugin UI shows the newest
    /// build: a read-only generated preview is reloaded from the last build output.
    func setStudioMode(_ mode: StudioMode) {
        studioMode = mode
        guard mode == .skin, let current = skin, !current.isEditable, let project = pluginProject,
              let generated = project.generatedSkinFolder,
              let fresh = try? SkinDocument.open(generated, isEditable: false) else { return }
        skin = fresh
        images.invalidate()
    }

    /// Save everything, then build the open project (the same folder the Studio edits).
    func buildOpenProject() {
        guard pluginProject != nil else { return }
        saveAll()
        build.project = projectURL
        section = .build
        Task { await build.runAll(toolchain) }
    }

    /// Run one build step (Build, Test, Preview, Validate) for the open project, saving first and showing the Build screen.
    func runBuildStep(_ kind: BuildRunner.Step.Kind) {
        guard pluginProject != nil else { return }
        saveAll()
        build.project = projectURL
        section = .build
        Task { await build.runStep(kind, toolchain) }
    }

    /// Fit the selected component (the first selected widget's group) to its slot.
    func fitSelectionToSlot() {
        guard let skin, let id = skin.selection.sorted().first, let node = skin.node(id: id) else { return }
        fitGroupToSlot(containing: node)
    }

    /// The scripted-UI files in the open project: TUI.json and any desktop layouts.
    var availableSkinFiles: [SkinFileKind] {
        guard let url = projectURL else { return [] }
        return SkinDocument.availableFiles(at: url)
    }

    /// Desktop layouts this project does not have yet.
    var missingDesktopLayouts: [SkinFileKind] {
        let have = Set(availableSkinFiles)
        return SkinFileKind.desktopKinds.filter { !have.contains($0) }
    }

    /// Create an empty desktop layout and open it. Unsaved edits to the current file are saved first.
    func createDesktopLayout(_ kind: SkinFileKind) {
        guard let url = projectURL else { return }
        if skin?.isDirty == true { saveAll() }
        do {
            let document = try SkinDocument.createDesktopLayout(kind, at: url)
            skin = document
            images.invalidate()
            statusMessage = "Created \(kind.rawValue)"
        } catch {
            lastError = "Could not create \(kind.rawValue): \(error.localizedDescription)"
        }
    }

    /// Switch the editor to another skin file (touch or a desktop layout). Unsaved edits are saved first.
    func openSkinFile(_ kind: SkinFileKind) {
        guard let url = projectURL, let current = skin, current.file != kind else { return }
        if current.isDirty { saveAll() }
        do {
            let document = try SkinDocument.open(url, file: kind)
            skin = document
            images.invalidate()
            statusMessage = "Editing \(kind.rawValue): \(document.tabs.count) \(document.tabs.count == 1 ? "page" : "pages")"
        } catch {
            lastError = "Could not open \(kind.rawValue): \(error.localizedDescription)"
        }
    }

    var hasUnsavedChanges: Bool { skin?.isDirty == true || layout?.isDirty == true || controllers.isDirty }

    func saveAll() {
        do {
            if skin?.isDirty == true { try skin?.save() }
            if layout?.isDirty == true { try layout?.save() }
            if controllers.isDirty { try controllers.save() }
            statusMessage = "Saved"
        } catch {
            lastError = "Could not save: \(error.localizedDescription)"
        }
    }

    func undo() { if studioMode == .layout { layout?.undo() } else { skin?.undo() } }
    func redo() { if studioMode == .layout { layout?.redo() } else { skin?.redo() } }
    var canUndo: Bool { studioMode == .layout ? layout?.canUndo == true : skin?.canUndo == true }
    var canRedo: Bool { studioMode == .layout ? layout?.canRedo == true : skin?.canRedo == true }

    /// Installs an already-built document (used by SwiftUI previews).
    func previewInstall(_ doc: SkinDocument, folder: URL, layout: LayoutDocument? = nil) {
        skin = doc
        self.layout = layout
        studioMode = layout != nil ? .layout : .skin
        projectURL = folder
        images.invalidate()
    }

    func closeProject() {
        skin = nil
        layout = nil
        projectURL = nil
        uiSource = .none
        // The agent follows the Studio: with no plugin open it works in the projects folder again.
        if !agent.isRunning { agent.workingDirectory = toolchain.projectsURL }
    }

    func saveSkin() {
        guard let skin else { return }
        do {
            try skin.save()
            statusMessage = "Saved \(skin.folder.lastPathComponent)/TUI.json"
        } catch {
            lastError = "Could not save: \(error.localizedDescription)"
        }
    }

    // MARK: Library insertion

    /// Generate a library component on a background task, write its artwork next
    /// to the skin, and insert (or swap) it in the current tab.
    /// `fitting` scales the result (artwork included) to fit that rectangle, centred on it.
    /// `replacing` are the entries a swap takes away, picked when the swap started; if the page changed while the
    /// new one was being made, nothing is replaced and the user is asked to swap again.
    func insert(_ item: LibraryItem, options: LibraryOptions, replacing old: [SceneNode] = [], fitting target: CGRect? = nil, within container: CGRect? = nil) {
        guard let skin, skin.isEditable else { return }
        let theme = self.theme
        var resolved = options
        if item.bindsParameter, resolved.parameter == nil { resolved.bindFreeParameters(for: item, in: skin) }
        let finalOptions = resolved
        let folder = skin.folder

        Task {
            let component = await item.render(theme, finalOptions, fittedInto: target, within: container)
            guard let component else { lastError = "Could not render “\(item.title)”."; return }
            do {
                try AssetWriter.write(component.assets, into: folder)
                // A bank's buttons each have their own parameter, so Redraw can't yet tell one bank from four
                // separate buttons: it is not offered for banks.
                if item.parameterCount == 1 {
                    origins(for: skin).record(GeneratedOrigin(item: item.id, options: finalOptions), forPaths: component.assets.keys)
                }
                images.invalidate()
                guard skin.addComponent(component, replacingEntries: old) else {
                    lastError = "The page changed while “\(item.title)” was being made, so nothing was swapped. Swap again."
                    return
                }
                statusMessage = old.isEmpty ? "Added \(item.title)" : "Swapped in \(item.title)"
            } catch {
                lastError = "Could not write artwork: \(error.localizedDescription)"
            }
        }
    }

    /// Save the selected widgets as a reusable component.
    func saveSelectionAsComponent(named name: String) {
        guard let skin else { return }
        do {
            let saved = try components.save(name: name, from: skin, nodes: skin.selectedNodes)
            statusMessage = "Saved “\(saved.name)” to My Components"
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Insert a saved component into the current tab.
    func insert(_ component: SavedComponent) {
        guard let skin, skin.isEditable else { return }
        let count = skin.currentTab?.nodes.count ?? 0
        let origin = CGPoint(x: 60 + CGFloat(count % 8) * 28, y: 60 + CGFloat(count % 8) * 28)
        do {
            let generated = try components.instantiate(component, at: origin, in: skin)
            try AssetWriter.write(generated.assets, into: skin.folder)
            images.invalidate()
            skin.addComponent(generated)
            statusMessage = "Added \(component.name)"
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// How many widgets, across all tabs, use the shared component definition `name`.
    func uses(ofSharedDefinition name: String) -> Int {
        (skin?.tabs ?? []).reduce(0) { $0 + $1.nodes.filter { $0.type == name }.count }
    }

    /// Whether `node` is part of a shared definition and can be restyled everywhere.
    func canSwapEverywhere(_ node: SceneNode) -> Bool {
        node.depth > 0 && node.sharedDefinition != nil && node.boundsKind == "Absolute" && !node.isContainer
    }

    /// Replace a widget inside a shared component with a library item, so every use of the component
    /// changes at once. The new artwork is scaled to the old widget's box. It reads its value through the
    /// component's own "Data" handle, so each use keeps the parameter it is bound to.
    func swapEverywhere(_ node: SceneNode, with item: LibraryItem) {
        guard let skin, skin.isEditable, canSwapEverywhere(node),
              let old = skin.entry(at: node.path), let local = ComponentCapture.boundsRect(of: old) else { return }
        let theme = self.theme
        var options = LibraryOptions()
        options.parameter = nil                 // the definition's Data handle is remapped per use
        options.origin = local.origin
        let finalOptions = options

        Task {
            let made = await item.render(theme, finalOptions, fittedInto: local)
            guard let component = made else { lastError = "Could not render “\(item.title)”."; return }
            replaceInDefinition(node, with: component, label: item.title)
        }
    }

    /// Same, with one of your saved components. Inside a shared component the widget reads the
    /// component's own "Data" handle, so a saved component can only bring one parameter along,
    /// and it cannot bring shared definitions of its own.
    func swapEverywhere(_ node: SceneNode, with saved: SavedComponent) {
        guard let skin, skin.isEditable, canSwapEverywhere(node),
              let old = skin.entry(at: node.path), let local = ComponentCapture.boundsRect(of: old) else { return }
        do {
            var component = try components.instantiate(saved, at: local.origin, in: skin)
            guard component.definitions.isEmpty else {
                lastError = "“\(saved.name)” contains shared components of its own, which can't go inside another shared component."
                return
            }
            let handles = ComponentCapture.parameterHandles(in: component.entries)
            guard handles.count <= 1 else {
                lastError = "“\(saved.name)” uses \(handles.count) parameters; inside a shared component a widget can read only one."
                return
            }
            // Read the component's Data handle instead of a fixed parameter.
            let table = Dictionary(uniqueKeysWithValues: handles.map { ($0, "Data") })
            component.entries = component.entries.map { entry in
                var entry = ComponentCapture.rewrite(entry, using: table)
                _ = entry.removeValue(at: [.key("handle remapping")])
                return entry
            }
            component = ComponentScaling.fitted(component, into: local)
            replaceInDefinition(node, with: component, label: saved.name)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Put `component`'s entries where `node` sits inside its shared definition. One undo step.
    private func replaceInDefinition(_ node: SceneNode, with component: GeneratedComponent, label: String) {
        guard let skin, case .index(let at)? = node.path.last else { return }
        let listPath = Array(node.path.dropLast())
        var component = component
        if component.entries.count == 1 {
            component.entries[0].setValue(.string(node.name), at: [.key("componentData"), .key("name")])
        }
        do {
            try AssetWriter.write(component.assets, into: skin.folder)
            images.invalidate()
            skin.edit { tree in
                guard var list = tree.value(at: listPath)?.arrayValue, list.indices.contains(at) else { return }
                list.remove(at: at)
                list.insert(contentsOf: component.entries, at: at)
                tree.setValue(.array(list), at: listPath)
            }
            statusMessage = "Restyled “\(node.sharedDefinition ?? "")” with \(label)"
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
        }
    }

    /// Whether a widget's artwork can be rescaled: a top-level, fixed-position widget that does not
    /// use a shared definition.
    func canScale(_ node: SceneNode) -> Bool {
        node.depth == 0 && node.boundsKind == "Absolute" && !node.isContainer && !node.isImported
            && SkinScene.builtInTypes.contains(node.type)
    }

    /// Rescale a widget and its artwork to fit `target`, never leaving `container` (its Q-Link row).
    /// The widget keeps its parameter binding, actions and order; the old artwork files stay on disk
    /// because other widgets may use them.
    func scale(_ node: SceneNode, toFit target: CGRect, within container: CGRect?) {
        guard let skin, skin.isEditable, canScale(node), let entry = skin.entry(at: node.path) else { return }
        var assets: [String: Data] = [:]
        for path in ComponentCapture.imagePaths(in: entry) {
            if let data = try? Data(contentsOf: skin.folder.appending(path: path)) { assets[path] = data }
        }
        let current = GeneratedComponent(assets: assets, entries: [entry], bounds: node.rect)
        let scaled = ComponentScaling.fitted(current, into: target, within: container)
        do {
            try AssetWriter.write(scaled.assets, into: skin.folder)
            images.invalidate()
            skin.addComponent(scaled, replacingEntries: [node])     // only this widget; its companions stay
            statusMessage = "Scaled “\(node.name)” to \(Int(scaled.bounds.width)) × \(Int(scaled.bounds.height))"
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
        }
    }

    /// Bring every touch-screen label up to the stage minimums: bigger text (the box grows with it,
    /// staying inside its Q-Link row) and a brighter colour from the theme where contrast is too low.
    /// One undo step. Shared labels are changed once and so change everywhere they are used.
    @discardableResult
    func fixStageReadability() -> (resized: Int, recoloured: Int) {
        guard let skin, skin.isEditable, !skin.file.isDesktop, skin.currentTab != nil else { return (0, 0) }
        skin.beginGesture()
        let (resized, recoloured) = applyStageFix(to: skin)
        skin.endGesture()
        statusMessage = resized + recoloured == 0
            ? "Everything already meets the stage minimums"
            : "Stage readability: \(resized) larger, \(recoloured) recoloured"
        return (resized, recoloured)
    }

    /// The colour a label is read against: the card, picture or segment painted under it, else the page.
    func colour(behind label: SceneNode, in skin: SkinDocument) -> RGBA {
        let page = RGBA.fromARGB(skin.currentTab?.backgroundColour) ?? theme.page
        return LabelBackdrop.colour(behind: label, in: skin.currentTab?.nodes ?? [], page: page) { path in
            skin.imageURL(path).flatMap(images.image(at:))
        }
    }

    /// The edits of `fixStageReadability` on the skin's current tab, without opening an undo step
    /// (the caller does), so Fix all can run it on every tab as one step.
    func applyStageFix(to skin: SkinDocument) -> (resized: Int, recoloured: Int) {
        guard let tab = skin.currentTab else { return (0, 0) }
        var resized = 0, recoloured = 0
        var seen = Set<String>()
        for node in tab.nodes where node.type == "Label" && !node.isContainer {
            // A shared label appears once per use; its definition only needs fixing once.
            if node.depth > 0, let shared = node.sharedDefinition, !seen.insert("\(shared)|\(node.path)").inserted { continue }
            let style = node.data["textStyle"]
            if let height = style?["font"]?["height"]?.doubleValue, height < stage.minTextPixels {
                skin.setData(at: [.key("textStyle"), .key("font"), .key("height")], .double(stage.minTextPixels), on: node)
                if skin.canMove(node) {
                    // The bigger box stays inside the label's slot (or its Q-Link row, off the grid).
                    let limit = node.depth == 0 ? SlotGrid.limit(for: node.rect, groups: tab.qlinkBounds) ?? tab.row(containing: node.rect) : tab.row(containing: node.rect)
                    let grown = StageFix.grownBox(node.rect, from: height, to: stage.minTextPixels, limit: limit)
                    if grown != node.rect { skin.setRect(id: node.id, to: grown) }
                }
                resized += 1
            }
            // The colour the text is read against: the card or segment under it, or the page where there is none.
            if let current = RGBA.fromARGB(style?["colour"]?.stringValue), current.a > 0.01,
               case let behind = colour(behind: node, in: skin),
               RGBA.contrast(current.over(behind), behind) < stage.minContrast,
               let better = theme.bestReadable(near: current, on: behind, required: stage.minContrast) {
                skin.setData(at: [.key("textStyle"), .key("colour")], .string(better.colour.argbString), on: node)
                recoloured += 1
            }
        }
        return (resized, recoloured)
    }

    /// Scale several widgets together about the centre of the group: positions and sizes grow by
    /// `factor`, artwork is redrawn, and bindings stay. Inside a Q-Link row the group stays inside it.
    /// Widgets that cannot be rescaled (shared components, proportional bounds) are only moved.
    /// One undo step. Returns how many widgets were rescaled.
    @discardableResult
    func scaleGroup(_ nodes: [SceneNode], by requested: CGFloat) -> Int {
        guard let skin, skin.isEditable, let tab = skin.currentTab, nodes.count > 1 else { return 0 }
        let union = nodes.map(\.rect).reduce(nodes[0].rect) { $0.union($1) }
        let rows = Set(nodes.compactMap { tab.row(containing: $0.rect) })
        let container = rows.count == 1 && nodes.allSatisfy({ tab.row(containing: $0.rect) != nil }) ? rows.first : nil
        let plan = ComponentScaling.groupPlan(union: union, requested: requested, container: container)

        var replacements: [(path: JSONPath, entry: JSON)] = []
        var assets: [String: Data] = [:]
        var moveOnly: [(id: String, rect: CGRect)] = []
        for node in nodes {
            let target = ComponentScaling.transform(node.rect, in: union, plan: plan)
            guard canScale(node), let entry = skin.entry(at: node.path) else {
                // Same size, moved with the group.
                moveOnly.append((node.id, CGRect(origin: CGPoint(x: target.midX - node.rect.width / 2, y: target.midY - node.rect.height / 2), size: node.rect.size)))
                continue
            }
            var own: [String: Data] = [:]
            for path in ComponentCapture.imagePaths(in: entry) {
                if let data = try? Data(contentsOf: skin.folder.appending(path: path)) { own[path] = data }
            }
            let scaled = ComponentScaling.scaled(GeneratedComponent(assets: own, entries: [entry], bounds: node.rect),
                                                 by: plan.factor, centredOn: CGPoint(x: target.midX, y: target.midY),
                                                 resampleArtwork: plan.factor != 1)
            assets.merge(scaled.assets) { current, _ in current }
            if let scaledEntry = scaled.entries.first { replacements.append((node.path, scaledEntry)) }
        }
        do {
            try AssetWriter.write(assets, into: skin.folder)
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
            return 0
        }
        images.invalidate()
        skin.beginGesture()
        skin.replaceEntries(replacements)
        for item in moveOnly where skin.node(id: item.id).map(skin.canMove) == true { skin.setRect(id: item.id, to: item.rect) }
        skin.endGesture()
        statusMessage = "Scaled \(replacements.count) widgets to \(Int((plan.factor * 100).rounded())) %"
        return replacements.count
    }

    /// Fit a whole component (its entries together) into its slot area (the slot, or the block of slots it
    /// covers): shrunk evenly when it is larger, then centred there, or with `centre` false only moved as far as
    /// needed to lie inside. Anything that cannot be rescaled (shared components) is only moved.
    func fitGroupToSlot(containing node: SceneNode, quiet: Bool = false, centre: Bool = true) {
        guard let skin, skin.isEditable, let top = skin.topLevelNode(of: node) else { return }
        let members = [top] + skin.companions(of: top)
        let union = members.map(\.rect).reduce(top.rect) { $0.union($1) }
        let slot = SlotGrid.limit(for: union, groups: skin.currentTab?.qlinkBounds ?? []) ?? SkinDocument.nearestSlot(to: union)
        let factor = min(1, slot.width / union.width, slot.height / union.height)
        var scaledNote = ""
        let mark = skin.undoMark
        defer { skin.collapseUndo(since: mark) }
        if factor < 0.999 {
            if members.count == 1, top.isContainer, !top.isImported,
               let result = resizeSharedComponent(top, to: CGSize(width: min(union.width, slot.width), height: min(union.height, slot.height))) {
                // A shared component: its definition is resized, and every use of it with it.
                scaledNote = (result.uses > 1 ? ", with all \(result.uses) uses of “\(top.type)”" : ", resized")
                    + Self.problemNote(result.problems)
            } else if members.count > 1, members.allSatisfy(canScale) {
                scaleGroup(members, by: factor)
                scaledNote = ", scaled to \(Int((factor * 100).rounded())) %"
            } else if members.count == 1, canScale(top) {
                scale(top, toFit: slot, within: nil)
                scaledNote = ", scaled to fit"
            } else {
                scaledNote = " (too large for the slot, and it can't be rescaled)"
            }
        }
        // Centre what is there now on the slot, or pull it just inside.
        let now = members.compactMap { skin.node(id: $0.id) }
        guard !now.isEmpty else { return }
        let area = now.map(\.rect).reduce(now[0].rect) { $0.union($1) }
        let inside = AutoFix.conform(area, minSide: 0, limit: slot)
        let dx = centre ? slot.midX - area.midX : inside.minX - area.minX
        let dy = centre ? slot.midY - area.midY : inside.minY - area.minY
        if factor >= 0.999, abs(dx) < 0.5, abs(dy) < 0.5 {
            if !quiet { statusMessage = "“\(top.name)” already fits its slot (\(Int(slot.width)) × \(Int(slot.height)))" }
            return
        }
        skin.beginGesture()
        for member in now where skin.canMove(member) {
            skin.setRect(id: member.id, to: member.rect.offsetBy(dx: dx, dy: dy))
        }
        skin.endGesture()
        if !quiet { statusMessage = "Fitted “\(top.name)” to its slot\(scaledNote)" }
    }

    /// Fit several components to their slots, as one undo step.
    func fitToSlots(_ components: [SceneNode]) {
        guard let skin, skin.isEditable, !components.isEmpty else { return }
        guard components.count > 1 else { fitGroupToSlot(containing: components[0]); return }
        let mark = skin.undoMark
        // Fitting moves and rescales entries in place, so their ids stay valid from one to the next.
        for component in components {
            if let current = skin.node(id: component.id) { fitGroupToSlot(containing: current, quiet: true) }
        }
        skin.collapseUndo(since: mark)
        statusMessage = "Fitted \(components.count) components to their slots"
    }

    /// Fit every slot component on the current page into its slot, as one undo step: components (and
    /// multi-entry controls such as a fader or the combobox) that are bound to a parameter and sit near the
    /// 4 x 4 grid. Panels, headings and loose widgets are left alone.
    @discardableResult
    func fitPageToSlots() -> Int {
        guard let skin, skin.isEditable, let tab = skin.currentTab else { return 0 }
        let mark = skin.undoMark
        var handled = Set<String>()
        var fitted = 0
        for node in tab.nodes where node.depth == 0 && !handled.contains(node.id) {
            guard let current = skin.node(id: node.id) else { continue }
            let members = [current] + skin.companions(of: current)
            handled.formUnion(members.map(\.id))
            let union = members.map(\.rect).reduce(current.rect) { $0.union($1) }
            let slot = SlotGrid.limit(for: union, groups: tab.qlinkBounds) ?? SkinDocument.nearestSlot(to: union)
            let bound = members.contains { $0.handle != nil }
            guard bound, members.count > 1 || current.isContainer, !current.isImported,
                  union.width <= slot.width + 62, union.height <= slot.height + 53,
                  hypot(slot.midX - union.midX, slot.midY - union.midY) <= 180 else { continue }
            fitGroupToSlot(containing: current, quiet: true)
            fitted += 1
        }
        skin.collapseUndo(since: mark)
        statusMessage = fitted == 0 ? "Nothing on this page needed fitting" : "Fitted \(fitted) component\(fitted == 1 ? "" : "s") to their slots"
        return fitted
    }

    /// Where a component is, independent of its position in the file (which moves when others are swapped).
    private struct Fingerprint {
        let type: String, rect: CGRect, handle: String?
        init(_ node: SceneNode) { type = node.type; rect = node.rect; handle = node.handle }
        @MainActor func locate(in skin: SkinDocument) -> SceneNode? {
            skin.currentTab?.nodes.first { $0.depth == 0 && $0.type == type && $0.rect == rect && $0.handle == handle }
        }
    }

    /// Swap every selected component for the same new one, as one undo step. Each keeps its own parameters and
    /// centre; the new ones are fitted into the old area and then into their slot. Components the new one cannot
    /// replace are left as they were and counted.
    @discardableResult
    func swapAll(_ nodes: [SceneNode], fitToSlot: Bool = true, using swapOne: (SceneNode) -> Void) -> (swapped: Int, left: Int) {
        guard let skin, skin.isEditable else { return (0, 0) }
        let targets = skin.componentTops(of: nodes).filter { !$0.isImported }
        guard !targets.isEmpty else { return (0, 0) }
        let mark = skin.undoMark
        // Each swap takes away its component plus whatever else was selected inside it; the selection changes
        // with every swap, so the original picks are found again before each one.
        let picked = skin.selectedNodes.compactMap { skin.topLevelNode(of: $0) }.map { Fingerprint($0) }
        var pending = targets.map { Fingerprint($0) }
        var made: [Fingerprint] = []
        var failed = 0
        for fingerprint in pending {
            guard let node = fingerprint.locate(in: skin) else { failed += 1; continue }
            lastError = nil
            skin.selection = Set(picked.compactMap { $0.locate(in: skin)?.id })
            swapOne(node)
            if lastError != nil { failed += 1; continue }
            // The inserted entries are selected; the first of them is the component itself.
            let inserted = skin.selectedNodes.filter { $0.depth == 0 }
            if let first = inserted.first(where: { skin.companions(of: $0).isEmpty == false }) ?? inserted.first {
                made.append(Fingerprint(first))
            }
        }
        pending.removeAll()
        var ids: [String] = []
        for fingerprint in made {
            guard let node = fingerprint.locate(in: skin) else { continue }
            if fitToSlot { fitGroupToSlot(containing: node, quiet: true) }
            ids.append(node.id)
        }
        skin.collapseUndo(since: mark)
        let fresh = ids.compactMap { skin.node(id: $0) }
        skin.selection = Set(fresh.flatMap { [$0.id] + skin.companions(of: $0).map(\.id) })
        let done = made.count
        statusMessage = "Swapped \(done) component\(done == 1 ? "" : "s")" + (failed > 0 ? "; left \(failed) alone" : "")
        if failed == 0 { lastError = nil }
        return (done, failed)
    }

    /// Swap every component of the same kind as `reference` on every page, as one undo step.
    func swapAllPages(like reference: SceneNode, using swapOne: (SceneNode) -> Void) {
        guard let skin, skin.isEditable, let top = skin.topLevelNode(of: reference) else { return }
        let type = top.type
        let original = skin.currentTabIndex
        let mark = skin.undoMark
        var swapped = 0, left = 0, pages = 0
        for index in skin.tabs.indices {
            skin.currentTabIndex = index
            let found = skin.components(ofType: type)
            guard !found.isEmpty else { continue }
            let result = swapAll(found, using: swapOne)
            swapped += result.swapped; left += result.left
            if result.swapped > 0 { pages += 1 }
        }
        skin.currentTabIndex = original
        skin.collapseUndo(since: mark)
        statusMessage = "Swapped \(swapped) component\(swapped == 1 ? "" : "s") on \(pages) page\(pages == 1 ? "" : "s")"
            + (left > 0 ? "; left \(left) alone" : "")
    }

    func swapAllPages(like reference: SceneNode, with component: SavedComponent, matchSize: Bool = true) {
        swapAllPages(like: reference) { swap($0, with: component, matchSize: matchSize) }
    }

    func swapAllPages(like reference: SceneNode, with item: LibraryItem, matchSize: Bool = true) {
        swapAllPages(like: reference) { swapNow($0, with: item, matchSize: matchSize) }
    }

    func swapAll(_ nodes: [SceneNode], with component: SavedComponent, matchSize: Bool = true) {
        swapAll(nodes) { swap($0, with: component, matchSize: matchSize) }
    }

    func swapAll(_ nodes: [SceneNode], with item: LibraryItem, matchSize: Bool = true) {
        swapAll(nodes) { swapNow($0, with: item, matchSize: matchSize) }
    }

    /// Replace a top-level widget with one of the saved components, keeping its centre and
    /// pointing the component's first parameter at the same parameter as the old widget.
    func swap(_ node: SceneNode, with component: SavedComponent, matchSize: Bool = true) {
        guard let skin, skin.isEditable else { return }
        let old = skin.entriesReplaced(bySwapping: node)          // the whole component, and whatever else is selected in it
        let area = old.reduce(old.first?.rect ?? node.rect) { $0.union($1.rect) }
        let origin = CGPoint(x: area.midX - component.size.width / 2, y: area.midY - component.size.height / 2)
        do {
            // Every parameter the old widget was wired to carries over, the main one (Data) first.
            var generated = try components.instantiate(component, at: origin, in: skin, bindTo: skin.wiredParameters(of: node))
            if matchSize { generated = ComponentScaling.fitted(generated, into: area, within: skin.currentTab?.row(containing: area)) }
            try AssetWriter.write(generated.assets, into: skin.folder)
            images.invalidate()
            skin.addComponent(generated, replacingEntries: old)
            statusMessage = "Swapped in \(component.name)"
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Restyle

    /// The record of which Library items drew the pictures in `skin`.
    func origins(for skin: SkinDocument) -> GeneratedOrigins {
        if let known = originStores[skin.folder] { return known }
        let made = GeneratedOrigins(folder: skin.folder, root: originsRoot)
        originStores[skin.folder] = made
        return made
    }

    /// The Library item and setup that drew `node`, when Plugin Studio made it.
    func origin(of node: SceneNode, in skin: SkinDocument) -> (item: LibraryItem, setup: GeneratedOrigin)? {
        let paths = skin.entriesReplaced(bySwapping: node).compactMap { skin.tui.value(at: $0.path) }.flatMap { ComponentCapture.imagePaths(in: $0) }
        guard let setup = origins(for: skin).origin(forPaths: paths),
              let item = ComponentLibrary.items.first(where: { $0.id == setup.item }) else { return nil }
        return (item, setup)
    }

    /// How many of `nodes` Plugin Studio can draw again.
    func restylable(_ nodes: [SceneNode]) -> Int {
        guard let skin else { return 0 }
        return skin.componentTops(of: nodes).filter { !$0.isImported && origin(of: $0, in: skin) != nil }.count
    }

    /// Draw the selected widgets again in the current theme, keeping their parameter, position and size.
    /// Widgets that were not made by Plugin Studio's Library are left alone and counted.
    func restyle(_ nodes: [SceneNode]) {
        guard let skin, skin.isEditable else { return }
        let tops = skin.componentTops(of: nodes).filter { !$0.isImported }
        let targets = tops.filter { origin(of: $0, in: skin) != nil }
        guard !targets.isEmpty else {
            statusMessage = "None of the selection was made by the Library, so there is nothing to redraw"
            return
        }
        let result = swapAll(targets, fitToSlot: false) { node in
            guard let found = origin(of: node, in: skin) else { return }
            swapNow(node, with: found.item, matchSize: true, setup: found.setup)
        }
        let leftOut = tops.count - targets.count
        statusMessage = "Redrew \(result.swapped) widget\(result.swapped == 1 ? "" : "s") in \(theme.name)"
            + (leftOut + result.left > 0 ? "; left \(leftOut + result.left) alone" : "")
    }

    /// What a library item needs to replace `node`: its options (parameter, names, centred origin) and the area it fills.
    private func swapPlan(for node: SceneNode, with item: LibraryItem, skin: SkinDocument) -> (options: LibraryOptions, area: CGRect, old: [SceneNode]) {
        let old = skin.entriesReplaced(bySwapping: node)
        let area = old.reduce(old.first?.rect ?? node.rect) { $0.union($1.rect) }
        var options = LibraryOptions()
        options.parameter = node.handle.flatMap(ParameterTable.parameterIndex(of:))
        if item.parameterCount > 1 {
            // A bank in place of several controls takes their parameters, in the order they were on the page.
            var seen: Set<Int> = []
            let bound = old.compactMap { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) }.filter { seen.insert($0).inserted }
            if let first = bound.first { options.parameter = first }
            options.moreParameters = Array(bound.dropFirst().prefix(item.parameterCount - 1))
        }
        if let parameter = options.parameter, let p = skin.params.parameter(at: parameter), p.isChoice {
            options.fullNames = p.choices
            if case .fits(let labels) = RadioLabelRule.evaluate(choices: p.choices).outcome { options.captions = labels }
        }
        // Centre the replacement on the old control.
        let probe = item.make(theme, { var o = options; o.frames = 2; return o }())
        let size = probe?.bounds.size ?? node.rect.size
        options.origin = CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        return (options, area, old)
    }

    /// Replace a node with another library item, keeping its centre and parameter.
    func swap(_ node: SceneNode, with item: LibraryItem, matchSize: Bool = true) {
        guard let skin else { return }
        let plan = swapPlan(for: node, with: item, skin: skin)
        insert(item, options: plan.options, replacing: plan.old, fitting: matchSize ? plan.area : nil,
               within: skin.currentTab?.row(containing: plan.area))
    }

    /// The same swap, finished before it returns: a batch of swaps needs each one done before the next starts.
    /// `setup` puts back how the old widget was made (bipolar, frame count…) when restyling.
    func swapNow(_ node: SceneNode, with item: LibraryItem, matchSize: Bool = true, setup: GeneratedOrigin? = nil) {
        guard let skin, skin.isEditable else { return }
        var plan = swapPlan(for: node, with: item, skin: skin)
        if let setup { plan.options = setup.applied(to: plan.options) }
        guard var made = item.make(theme, plan.options) else { lastError = "Could not render “\(item.title)”."; return }
        if matchSize { made = ComponentScaling.fitted(made, into: plan.area, within: skin.currentTab?.row(containing: plan.area)) }
        do {
            try AssetWriter.write(made.assets, into: skin.folder)
            if item.parameterCount == 1 {
                origins(for: skin).record(GeneratedOrigin(item: item.id, options: plan.options), forPaths: made.assets.keys)
            }
            images.invalidate()
            skin.addComponent(made, replacingEntries: plan.old)
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
        }
    }
}
