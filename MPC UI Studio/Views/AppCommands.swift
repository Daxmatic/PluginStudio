//
//  AppCommands.swift
//  MPC UI Studio
//
//  The menu bar. Studio-only commands (zoom, Play, panels) reach the open
//  Studio through a focused value, so they are greyed out on other screens.
//

import SwiftUI

/// What the Studio offers to the menu bar.
struct StudioActions {
    var isPlaying: Bool
    var zoomIn: () -> Void
    var zoomOut: () -> Void
    var fit: () -> Void
    var togglePlay: () -> Void
    var resetValues: () -> Void
    var showPanel: (StudioView.RightTab) -> Void
}

extension FocusedValues {
    @Entry var studioActions: StudioActions?
}

struct AppCommands: Commands {
    let model: AppModel
    @FocusedValue(\.studioActions) private var studio
    @Environment(\.openWindow) private var openWindow

    private var hasSkin: Bool { model.skin != nil }
    private var canBuild: Bool { model.pluginProject != nil && !model.build.isRunning }

    private func moveSelection(by step: Int) {
        guard let skin = model.skin, skin.selection.count == 1, let id = skin.selection.first else { return }
        skin.reorder(id: id, by: step)
    }

    private func stepPage(_ delta: Int) {
        guard let skin = model.skin, skin.tabs.count > 1 else { return }
        skin.currentTabIndex = (skin.currentTabIndex + delta + skin.tabs.count) % skin.tabs.count
        skin.selection = []
    }

    var body: some Commands {
        // App menu: Settings… is the Setup screen (SDK paths, agent, checks)
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { model.section = .setup }
                .keyboardShortcut(",")
        }

        // File
        CommandGroup(replacing: .newItem) {
            Button("New Plugin…") { model.section = .agent; model.requestNewPlugin() }
                .keyboardShortcut("n")
            Button("Open Project…") { model.chooseAndOpenProject() }
                .keyboardShortcut("o")
            Menu("Open Recent") {
                let projects = model.recentProjects
                if projects.isEmpty { Text("No projects yet") }
                ForEach(projects, id: \.self) { url in
                    Button(url.lastPathComponent) { model.openProject(url) }
                }
                Divider()
                Button("Other Folder…") { model.chooseAndOpenProject() }
            }
            Divider()
            Button("Close Project") { model.closeProject() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(model.projectURL == nil)
            Button("Show Project in Finder") {
                if let url = model.projectURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            .disabled(model.projectURL == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { model.saveAll() }
                .keyboardShortcut("s")
                .disabled(!model.hasUnsavedChanges)
        }

        // Edit
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { model.undo() }
                .keyboardShortcut("z")
                .disabled(!model.canUndo)
            Button("Redo") { model.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Duplicate Selection") { if let skin = model.skin { skin.duplicate(ids: skin.selection) } }
                .keyboardShortcut("d")
                .disabled(model.skin?.selection.isEmpty ?? true)
            Button("Delete Selection") { if let skin = model.skin { skin.delete(ids: skin.selection) } }
                .disabled(model.skin?.selection.isEmpty ?? true)
            Button("Deselect") { model.skin?.selection = [] }
                .disabled(model.skin?.selection.isEmpty ?? true)
        }

        // Build (installing on the MPC is never a shortcut; it stays a deliberate button on the Build screen)
        CommandMenu("Build") {
            Button("Build Everything") { model.buildOpenProject() }
                .keyboardShortcut("b")
                .disabled(!canBuild)
            Button("Compile Only") { model.runBuildStep(.build) }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled(!canBuild)
            Button("Render Previews") { model.runBuildStep(.preview) }
                .keyboardShortcut("r")
                .disabled(!canBuild)
            Button("Run Tests") { model.runBuildStep(.test) }
                .keyboardShortcut("u")
                .disabled(!canBuild)
            Button("Validate") { model.runBuildStep(.validate) }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(!canBuild)
            Divider()
            Button("Stop") { model.build.cancel() }
                .keyboardShortcut(".")
                .disabled(!model.build.isRunning)
        }

        // View
        CommandMenu("Studio") {
            Button("Play Mode") { studio?.togglePlay() }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(studio == nil)
            Button("Reset Played Values") { studio?.resetValues() }
                .disabled(studio?.isPlaying != true)
            Divider()
            Button("Inspector") { studio?.showPanel(.inspector) }
                .keyboardShortcut("1", modifiers: [.command, .option])
                .disabled(studio == nil)
            Button("Library") { studio?.showPanel(.library) }
                .keyboardShortcut("2", modifiers: [.command, .option])
                .disabled(studio == nil)
            Button("Q-Links") { studio?.showPanel(.qlinks) }
                .keyboardShortcut("4", modifiers: [.command, .option])
                .disabled(studio == nil)
            Button("Params") { studio?.showPanel(.params) }
                .keyboardShortcut("5", modifiers: [.command, .option])
                .disabled(studio == nil)
            Button("Checks") { studio?.showPanel(.checks) }
                .keyboardShortcut("3", modifiers: [.command, .option])
                .disabled(studio == nil)
            Divider()
            Button("Select All Like Selection") {
                if let skin = model.skin, let id = skin.selection.sorted().first, let node = skin.node(id: id) {
                    let n = skin.selectAllLike(node)
                    model.statusMessage = "Selected \(n) component\(n == 1 ? "" : "s") of the same kind"
                }
            }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(model.skin?.selection.isEmpty ?? true)
            Button("Fit Component to Slot") { model.fitSelectionToSlot() }
                .keyboardShortcut("l")
                .disabled(model.skin?.selection.isEmpty ?? true)
            Button("Fit All Components on Page to Slots") { model.fitPageToSlots() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!hasSkin)
            Button("Bring Forward") { moveSelection(by: 1) }
                .keyboardShortcut("]")
                .disabled(model.skin?.selection.count != 1)
            Button("Send Backward") { moveSelection(by: -1) }
                .keyboardShortcut("[")
                .disabled(model.skin?.selection.count != 1)
            Button("Previous Page") { stepPage(-1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(!hasSkin)
            Button("Next Page") { stepPage(1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(!hasSkin)
            Divider()
            Button("Fix All Pages to SDK Values") { model.fixAllIssues() }
                .disabled(!hasSkin)
            Button("Fix Stage Readability") { _ = model.fixStageReadability() }
                .disabled(!hasSkin)
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                Button("Go to \(section.rawValue)") { model.section = section }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Divider()
            Button("Zoom In") { studio?.zoomIn() }
                .keyboardShortcut("+")
                .disabled(studio == nil)
            Button("Zoom Out") { studio?.zoomOut() }
                .keyboardShortcut("-")
                .disabled(studio == nil)
            Button("Fit Canvas to Window") { studio?.fit() }
                .keyboardShortcut("0")
                .disabled(studio == nil)
            Divider()
        }

        // Help
        CommandGroup(replacing: .help) {
            Button("Plugin Studio Help") { openWindow(id: HelpView.windowID) }
                .keyboardShortcut("?")
            Button("Quick-Start Tutorial") { openWindow(id: HelpView.windowID, value: HelpTopic.tutorial.id) }
            Button("Keyboard Shortcuts") { openWindow(id: HelpView.windowID, value: HelpTopic.shortcuts.id) }
        }
    }
}
