import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct DesktopLayoutTests {

    nonisolated private static let fabric = URL(fileURLWithPath: "/Users/dax/Development/projects/audio/mpc-plugins/AIR_Fabric_Select/Plugin Skins")
    nonisolated static var hasFabric: Bool {
        FileManager.default.fileExists(atPath: fabric.appending(path: "GUI-Popout.json").path)
    }

    private func temp() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mpcstudio-desktop-\(UUID().uuidString)")
    }

    // MARK: Opening

    @Test(.enabled(if: DesktopLayoutTests.hasFabric, "The AIR Fabric Select skin is not on this machine"))
    func findsTheDesktopFilesInAProject() throws {
        let files = SkinDocument.availableFiles(at: Self.fabric)
        #expect(files == [.touch, .desktop, .popout])
        #expect(SkinFileKind.touch.isDesktop == false && SkinFileKind.popout.isDesktop)
    }

    @Test(.enabled(if: DesktopLayoutTests.hasFabric, "The AIR Fabric Select skin is not on this machine"))
    func importedOverlaysAreRecognisedAndReadOnly() throws {
        let gui = try SkinDocument.open(Self.fabric, file: .desktop, isEditable: false)
        let keys = SkinScene.importedKeys(in: gui.tui, folder: gui.folder)
        #expect(keys.isSuperset(of: ["knob overlay", "menu overlay"]))
        let imported = gui.tabs.flatMap(\.nodes).filter(\.isImported)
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

    @Test(.enabled(if: DesktopLayoutTests.hasFabric, "The AIR Fabric Select skin is not on this machine"))
    func desktopTabsUseTheirOwnDesignSize() throws {
        let popout = try SkinDocument.open(Self.fabric, file: .popout, isEditable: false)
        let tab = try #require(popout.currentTab)
        #expect(popout.tabs.count == 1)                          // a desktop file has one tab
        #expect(tab.canvas.size != MPCScreen.tabArea.size)       // not the 1280 × 628 touch screen
        #expect(tab.canvas.width > 1280)
        #expect(tab.scale > 0)
        #expect(tab.nodes.count > 100)

        let touch = try SkinDocument.open(Self.fabric, file: .touch, isEditable: false)
        #expect(touch.currentTab?.canvas == MPCScreen.tabArea)
    }

    @Test(.enabled(if: DesktopLayoutTests.hasFabric, "The AIR Fabric Select skin is not on this machine"))
    func desktopWidgetsAreRecognised() throws {
        let popout = try SkinDocument.open(Self.fabric, file: .popout, isEditable: false)
        let nodes = try #require(popout.currentTab?.nodes)
        let guiKnobs = nodes.filter { $0.type == "GuiKnob" }
        #expect(!guiKnobs.isEmpty)
        #expect(guiKnobs.allSatisfy { $0.category == .knob && !$0.isContainer })
        #expect(nodes.filter { $0.type == "GuiButton" }.allSatisfy { $0.category == .button })
        // Everything the file uses is either a known widget or one of its own components.
        let unknown = Set(nodes.filter { $0.category == .other }.map(\.type))
        #expect(unknown.isEmpty, "unrecognised widget types: \(unknown.sorted())")
    }

    @Test(.enabled(if: DesktopLayoutTests.hasFabric, "The AIR Fabric Select skin is not on this machine"))
    func theDesktopLayoutHasNoQLinksAndTheTouchUIKeepsThem() throws {
        #expect(try SkinDocument.open(Self.fabric, file: .popout, isEditable: false).qlinks == nil)
        #expect(try SkinDocument.open(Self.fabric, file: .touch, isEditable: false).qlinks != nil)
    }

    // MARK: Saving

    @Test(.enabled(if: DesktopLayoutTests.hasFabric, "The AIR Fabric Select skin is not on this machine"))
    func savingWritesOnlyTheDesktopFileAndKeepsABackup() throws {
        let folder = temp()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = try Data(contentsOf: Self.fabric.appending(path: "GUI.json"))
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
