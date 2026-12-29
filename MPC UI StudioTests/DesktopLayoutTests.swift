import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct DesktopLayoutTests {

    /// A small project with all three kinds of skin file, built here so the tests never depend on another plugin's folder:
    /// a touch skin with Q-Links, and two desktop layouts with desktop widgets and an overlay imported from a shared file.
    private func makeProject() throws -> URL {
        let project = temp()
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)

        let touch = SkinDocument(folder: project, tui: SkinTemplates.blankTUI(tabName: "Main", background: "ff1e1d1e"),
                                 qlinks: nil, params: ParameterTable())
        var options = LibraryOptions()
        options.parameter = 1
        let knob = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" }?.make(.glowOnNight, options))
        try AssetWriter.write(knob.assets, into: project)
        touch.addComponent(knob)
        // A skin with a knob has Q-Links; the document writes them next to the skin.
        touch.edit({ _ in }, qlinks: { _ in })
        try touch.save()

        // The overlays a desktop skin imports from a shared file.
        let overlays = #"{"componentDefinitions":{"localComponentDefinitions":[{"key":"knob overlay","value":{}},{"key":"menu overlay","value":{}}]}}"#
        try Data(overlays.utf8).write(to: project.appending(path: "Overlays.json"))

        for kind in [SkinFileKind.desktop, .popout] {
            let doc = try SkinDocument.createDesktopLayout(kind, at: project)
            doc.edit { tree in
                tree.setValue(.array([.string("Overlays.json")]),
                              at: [.key("pageData"), .key("componentDefinitions"), .key("importFiles")])
            }
            var x: CGFloat = 40
            for type in ["GuiKnob", "GuiKnob", "GuiButton", "GuiButton", "knob overlay"] {
                let data = JSON.object(JSONObject(pairs: [("version", .int(1))]))
                let rect = CGRect(x: x, y: 60, width: 80, height: 80)
                doc.addComponent(GeneratedComponent(
                    entries: [EntryBuilder.entry(name: type, type: type, data: data, rect: rect, parameter: 2)], bounds: rect))
                x += 100
            }
            try doc.save()
        }
        return project
    }

    private func temp() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mpcstudio-desktop-\(UUID().uuidString)")
    }

    // MARK: Opening

    @Test func findsTheDesktopFilesInAProject() throws {
        let project = try makeProject()
        defer { try? FileManager.default.removeItem(at: project) }
        let files = SkinDocument.availableFiles(at: project)
        #expect(files == [.touch, .desktop, .popout])
        #expect(SkinFileKind.touch.isDesktop == false && SkinFileKind.popout.isDesktop)
    }

    @Test func importedOverlaysAreRecognisedAndReadOnly() throws {
        let project = try makeProject()
        defer { try? FileManager.default.removeItem(at: project) }
        let gui = try SkinDocument.open(project, file: .desktop, isEditable: false)
        let keys = SkinScene.importedKeys(in: gui.tui, folder: gui.folder)
        #expect(keys.isSuperset(of: ["knob overlay", "menu overlay"]))
        let imported = gui.tabs.flatMap(\.nodes).filter(\.isImported)
        #expect(!imported.isEmpty)
        for node in imported { #expect(node.category == .overlay && !node.isContainer) }
        #expect(gui.tabs.flatMap(\.nodes).filter { $0.category == .other }.allSatisfy { !keys.contains($0.type) })
    }

    @Test func aNewDesktopLayoutOpensEmptyWithItsOwnSizeAndNeverOverwrites() throws {
        let project = temp()
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }

        let created = try SkinDocument.createDesktopLayout(.popout, at: project)
        #expect(created.file == .popout)
        let tab = try #require(created.currentTab)
        #expect(tab.canvas.size == SkinFileKind.popout.defaultSize && tab.scale == 0.5)
        #expect(tab.nodes.isEmpty)

        // It reopens from disk, and can take a component.
        let reopened = try SkinDocument.open(project, file: .popout)
        #expect(reopened.tabs.count == 1 && reopened.currentTab?.canvas == tab.canvas)
        #expect(SkinDocument.availableFiles(at: project) == [.popout])

        // A second create must not clobber the file.
        #expect(throws: (any Error).self) { try SkinDocument.createDesktopLayout(.popout, at: project) }
        // Program Edit panels use the 718 design height.
        let panel = try SkinDocument.createDesktopLayout(.programEdit, at: project)
        #expect(panel.currentTab?.canvas.height == 718)
    }

    @Test func desktopTabsUseTheirOwnDesignSize() throws {
        let project = try makeProject()
        defer { try? FileManager.default.removeItem(at: project) }
        let popout = try SkinDocument.open(project, file: .popout, isEditable: false)
        let tab = try #require(popout.currentTab)
        #expect(popout.tabs.count == 1)                          // a desktop file has one tab
        #expect(tab.canvas.size != MPCScreen.tabArea.size)       // not the 1280 × 628 touch screen
        #expect(tab.canvas.width > 1280)
        #expect(tab.scale > 0)
        #expect(tab.nodes.count == 5)

        let touch = try SkinDocument.open(project, file: .touch, isEditable: false)
        #expect(touch.currentTab?.canvas == MPCScreen.tabArea)
    }

    @Test func desktopWidgetsAreRecognised() throws {
        let project = try makeProject()
        defer { try? FileManager.default.removeItem(at: project) }
        let popout = try SkinDocument.open(project, file: .popout, isEditable: false)
        let nodes = try #require(popout.currentTab?.nodes)
        let guiKnobs = nodes.filter { $0.type == "GuiKnob" }
        #expect(!guiKnobs.isEmpty)
        #expect(guiKnobs.count == 2)
        #expect(guiKnobs.allSatisfy { $0.category == .knob && !$0.isContainer })
        #expect(nodes.filter { $0.type == "GuiButton" }.allSatisfy { $0.category == .button })
        // Everything the file uses is either a known widget or one of its own components.
        let unknown = Set(nodes.filter { $0.category == .other }.map(\.type))
        #expect(unknown.isEmpty, "unrecognised widget types: \(unknown.sorted())")
    }

    @Test func theDesktopLayoutHasNoQLinksAndTheTouchUIKeepsThem() throws {
        let project = try makeProject()
        defer { try? FileManager.default.removeItem(at: project) }
        #expect(try SkinDocument.open(project, file: .popout, isEditable: false).qlinks == nil)
        #expect(try SkinDocument.open(project, file: .touch, isEditable: false).qlinks != nil)
    }

    // MARK: Saving

    @Test func savingWritesOnlyTheDesktopFileAndKeepsABackup() throws {
        let project = try makeProject()
        defer { try? FileManager.default.removeItem(at: project) }
        // Only the desktop file is copied, so a touch skin and Q-Links must not appear next to it.
        let folder = temp()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try Data(contentsOf: project.appending(path: "GUI.json"))
        try original.write(to: folder.appending(path: "GUI.json"))

        let doc = try SkinDocument.open(folder, file: .desktop)
        let node = try #require(doc.currentTab?.nodes.first { $0.depth == 0 && doc.canMove($0) })
        doc.move(ids: [node.id], by: CGSize(width: 12, height: 0))
        try doc.save()

        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "GUI.json.original").path))
        #expect(try Data(contentsOf: folder.appending(path: "GUI.json.original")) == original)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "TUI.json").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "Q-Links.json").path))

        let reopened = try SkinDocument.open(folder, file: .desktop)
        let moved = try #require(reopened.currentTab?.nodes.first { $0.id == node.id })
        #expect(moved.rect.minX == node.rect.minX + 12)
        #expect(reopened.currentTab?.nodes.count == doc.currentTab?.nodes.count)
    }

    // MARK: Checks

    private func document(_ file: SkinFileKind) throws -> SkinDocument {
        let doc = SkinDocument(folder: temp(), tui: SkinTemplates.blankTUI(tabName: "Main", background: "ff1e1d1e"),
                               qlinks: nil, params: ParameterTable(), file: file)
        var options = LibraryOptions()
        options.parameter = 0
        let lamp = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" }?.make(.glowOnNight, options))
        doc.addComponent(lamp)
        let label = try #require(ComponentLibrary.items.first { $0.id == "label-value" }?.make(.glowOnNight, options))
        doc.addComponent(label)
        let button = try #require(doc.currentTab?.nodes.first { $0.type == "Button" })
        doc.setRect(id: button.id, to: CGRect(x: 20, y: 20, width: 30, height: 30))
        let text = try #require(doc.currentTab?.nodes.first { $0.type == "Label" })
        doc.setData(at: [.key("textStyle"), .key("font"), .key("height")], .double(14), on: text)
        return doc
    }

    @Test func touchRulesDoNotApplyOnTheDesktop() throws {
        let touch = SkinLinter.lint(tab: try #require(try document(.touch).currentTab), folder: temp(), file: .touch)
        #expect(touch.contains { $0.message.contains("touch controls need at least") })
        #expect(touch.contains { $0.message.contains("SDK asks for at least 22") && $0.message.contains("stage minimum") })

        let desktop = SkinLinter.lint(tab: try #require(try document(.desktop).currentTab), folder: temp(), file: .desktop)
        #expect(!desktop.contains { $0.message.contains("touch controls") })
        #expect(!desktop.contains { $0.message.contains("touch text") || $0.message.contains("stage minimum") })
        // 14 px at scale 1 is under 12 pt on screen.
        #expect(desktop.contains { $0.message.contains("on screen") && $0.message.contains("14") })
    }

    @Test func desktopTextIsJudgedAtWindowScale() throws {
        let doc = try document(.desktop)
        let tab = try #require(doc.currentTab)
        // The same 14 px text at 2× is 28 px on screen: fine.
        let scaled = SkinTab(index: tab.index, name: tab.name, fnKeyIndex: 0, fnKeySubIndex: 0, version: 3, tabPath: tab.tabPath,
                             rootPath: tab.rootPath, backgroundColour: tab.backgroundColour, backgroundImage: nil, qlinkBounds: [],
                             nodes: tab.nodes, canvas: tab.canvas, scale: 2)
        #expect(!SkinLinter.lint(tab: scaled, folder: temp(), file: .desktop).contains { $0.message.contains("on screen") })
    }
}
