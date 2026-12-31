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
    var theme: Theme = Theme.flat[0]
    /// The theme picked in the Library, before any colour edits; edits are measured against it.
    var themeBase: Theme = Theme.flat[0]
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
        await prepareFlatStyles()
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

    // MARK: Restyle

    /// The record of which Library items drew the pictures in `skin`.
    func origins(for skin: SkinDocument) -> GeneratedOrigins {
        if let known = originStores[skin.folder] { return known }
        let made = GeneratedOrigins(folder: skin.folder, root: originsRoot)
        originStores[skin.folder] = made
        return made
    }
}
