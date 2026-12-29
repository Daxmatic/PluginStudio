import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct CreateComponentTests {

    private func skinWithToggle() throws -> (AppModel, SkinDocument) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-create-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        var options = LibraryOptions()
        options.parameter = 7
        options.origin = CGPoint(x: 100, y: 100)
        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        let made = try #require(item.make(.inkOnPaper, options))
        try AssetWriter.write(made.assets, into: folder)
        skin.addComponent(made)
        let model = AppModel()
        model.setPreviewSkin(skin, folder: folder)
        return (model, skin)
    }

    @Test func widgetsBecomeOneNamedSharedComponentThatCanBeDuplicatedAndRenamed() throws {
        let (model, skin) = try skinWithToggle()
        let selected = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        #expect(selected.count == 3)                    // button, name label, value label

        let id = try #require(model.createComponent(named: "B1", from: selected))
        let tops = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        #expect(tops.count == 1)
        let instance = try #require(tops.first { $0.id == id })
        #expect(instance.name == "B1")
        #expect(instance.type == "B1")
        #expect(instance.handle == "Parameter 7")
        // Its parts read Data from the instance, so a copy can be bound elsewhere.
        #expect(skin.currentTab?.nodes.filter { $0.depth == 1 }.count == 4)

        // Like the example skins: a toggle action on the component, a focus frame, parts that never take focus.
        let definition = try #require(skin.tui["pageData"].map(SkinScene.localDefinitions)?["B1"]?.value)
        #expect(definition["actions"]?.arrayValue?.first?["handler"]?.stringValue == "Toggle Switch")
        let parts = definition["componentsData"]?.arrayValue ?? []
        #expect(parts.first?["componentData"]?["type"]?.stringValue == "Focus")
        #expect(parts.allSatisfy { $0["bounds"]?["acceptsHWFocus"]?.stringValue == "No" })

        skin.duplicate(ids: [id])
        let copy = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 && $0.id != id }.first)
        skin.rename(copy, to: "B2")
        skin.bind(try #require(skin.node(id: copy.id)), toParameter: 8)
        let renamed = try #require(skin.node(id: copy.id))
        #expect(renamed.name == "B2" && renamed.type == "B1")
        #expect(renamed.handle == "Parameter 8")
        #expect(skin.node(id: id)?.handle == "Parameter 7")
    }

    @Test func aTakenNameGetsADifferentDefinitionKey() throws {
        let (model, skin) = try skinWithToggle()
        let first = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        _ = model.createComponent(named: "Row", from: first)
        var options = LibraryOptions()
        options.parameter = 9
        options.origin = CGPoint(x: 400, y: 100)
        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        skin.addComponent(try #require(item.make(.inkOnPaper, options)))
        let second = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 && $0.type != "Row" })
        _ = model.createComponent(named: "Row", from: second)
        let types = Set(skin.currentTab?.nodes.filter { $0.depth == 0 }.map(\.type) ?? [])
        #expect(types == ["Row", "Row_2"])
    }
}

@MainActor
struct ComponentMoveTests {
    @Test func aSelectedComponentMovesAsOneThingEvenWithItsPartsSelected() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-move-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        var options = LibraryOptions()
        options.parameter = 7
        options.origin = CGPoint(x: 100, y: 100)
        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        let made = try #require(item.make(.inkOnPaper, options))
        try AssetWriter.write(made.assets, into: folder)
        skin.addComponent(made)
        let model = AppModel()
        model.setPreviewSkin(skin, folder: folder)
        let parts = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        let id = try #require(model.createComponent(named: "B1", from: parts))

        let before = try #require(skin.currentTab?.nodes.map { ($0.id, $0.rect) })
        // The component and all its parts selected, as when you click the component in Layers.
        skin.move(ids: skin.family(of: id), by: CGSize(width: 10, height: 5))
        let after = try #require(skin.currentTab?.nodes)
        for (nodeID, rect) in before {
            let moved = try #require(after.first { $0.id == nodeID })
            // Every node, the parts included, ends up exactly 10, 5 further: nothing moved twice.
            #expect(moved.rect.origin == CGPoint(x: rect.origin.x + 10, y: rect.origin.y + 5))
        }
    }
}

@MainActor
struct DefinitionRenameTests {
    @Test func renamingAComponentChangesItsDefinitionAndEveryCopy() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-rename-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        var options = LibraryOptions()
        options.parameter = 3
        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        let made = try #require(item.make(.inkOnPaper, options))
        try AssetWriter.write(made.assets, into: folder)
        skin.addComponent(made)
        let model = AppModel()
        model.setPreviewSkin(skin, folder: folder)
        let parts = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        let id = try #require(model.createComponent(named: "b1", from: parts))
        skin.duplicate(ids: [id])
        #expect(skin.currentTab?.nodes.filter { $0.depth == 0 && $0.type == "b1" }.count == 2)

        #expect(skin.renameDefinition("b1", to: "Pad"))
        let tops = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        #expect(tops.allSatisfy { $0.type == "Pad" })
        #expect(skin.definitionKeys.contains("Pad") && !skin.definitionKeys.contains("b1"))
        // The parts still resolve through the renamed definition.
        #expect(skin.currentTab?.nodes.filter { $0.depth == 1 }.count == 8)
        // A taken name is refused.
        #expect(!skin.canNameDefinition("Pad", replacing: "other"))
    }
}

@MainActor
struct PagedListTests {
    @Test func laterPagesLandOnTheFirstPagesPlacesAndShowByPageNumber() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-paged-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        for i in 0..<4 {
            var options = LibraryOptions()
            options.parameter = i + 1; options.frames = 2
            options.origin = CGPoint(x: 50, y: 40 + CGFloat(i) * 120)
            let made = try #require(item.make(.inkOnPaper, options))
            try AssetWriter.write(made.assets, into: folder)
            skin.addComponent(made)
        }
        let model = AppModel()
        model.setPreviewSkin(skin, folder: folder)
        let rows = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        let ys = rows.map(\.rect.minY).sorted()

        #expect(model.makePagedList(of: rows, rowsPerPage: 2, pageParameter: 9) == 2)
        let after = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        let byParam = Dictionary(uniqueKeysWithValues: after.compactMap { n in n.handle.map { ($0, n) } })
        // Rows 1 and 3 share a place, rows 2 and 4 share the other.
        #expect(byParam["Parameter 1"]?.rect.minY == ys[0] && byParam["Parameter 3"]?.rect.minY == ys[0])
        #expect(byParam["Parameter 2"]?.rect.minY == ys[1] && byParam["Parameter 4"]?.rect.minY == ys[1])
        let first = try #require(byParam["Parameter 1"])
        let third = try #require(byParam["Parameter 3"])
        #expect(skin.showOnlyCondition(of: first)?.choice == 0)
        let later = try #require(skin.showOnlyCondition(of: third))
        #expect(later.parameter == 9 && later.choice == 1 && later.count == 2)

        // One undo step puts everything back.
        skin.undo()
        let undone = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 }.map(\.rect.minY).sorted())
        #expect(undone == ys)
    }
}
