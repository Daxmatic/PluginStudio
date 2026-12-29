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
        #expect(skin.currentTab?.nodes.filter { $0.depth == 1 }.count == 3)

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
