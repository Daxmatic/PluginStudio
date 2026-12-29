import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct RestyleTests {

    private func temp(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "restyle-\(name)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A skin with one placeholder knob, and a model whose records stay in a temporary folder.
    private func fixture() throws -> (model: AppModel, doc: SkinDocument, node: SceneNode) {
        let empty = JSON.object(JSONObject(pairs: []))
        let doc = SkinDocument.blank(in: temp("skin"))
        doc.addComponent(GeneratedComponent(entries: [
            EntryBuilder.entry(name: "Drive", type: "tape knobUni", data: empty, rect: CGRect(x: 23, y: 45, width: 278, height: 107), parameter: 3)
        ]))
        let model = AppModel(components: ComponentStore(root: temp("store")))
        model.originsRoot = temp("origins")
        model.setPreviewSkin(doc, folder: doc.folder)
        let node = try #require(doc.currentTab?.nodes.first { $0.name == "Drive" })
        return (model, doc, node)
    }

    private func imagePaths(_ doc: SkinDocument) -> Set<String> {
        let entries = (doc.currentTab?.nodes ?? []).filter { $0.depth == 0 }.compactMap { doc.tui.value(at: $0.path) }
        return Set(entries.flatMap { ComponentCapture.imagePaths(in: $0) })
    }

    @Test func aWidgetFromTheLibraryIsRedrawnInTheNewTheme() throws {
        let (model, doc, placeholder) = try fixture()
        let arc = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        model.theme = .glowOnNight
        model.swapNow(placeholder, with: arc)
        let placed = try #require(doc.currentTab?.nodes.first { $0.depth == 0 && $0.handle == "Parameter 3" })
        let before = imagePaths(doc)
        #expect(model.restylable([placed]) == 1)

        model.theme = Theme.inkOnPaper.customised(from: .inkOnPaper) { $0.outline = 3 }
        doc.selection = [placed.id]
        model.restyle([placed])

        let after = try #require(doc.currentTab?.nodes.first { $0.depth == 0 && $0.handle == "Parameter 3" })
        #expect(after.handle == "Parameter 3")                       // the parameter stays
        #expect(imagePaths(doc) != before)                           // drawn again: new pictures
        #expect(imagePaths(doc).allSatisfy { $0.contains("custom-") })
    }

    @Test func aWidgetThatWasNotMadeByTheLibraryIsLeftAlone() throws {
        let (model, doc, node) = try fixture()
        #expect(model.restylable([node]) == 0)
        let before = imagePaths(doc)
        model.restyle([node])
        #expect(imagePaths(doc) == before)
    }

    @Test func theSetupOfAWidgetIsPutBackWhenItIsRedrawn() throws {
        var options = LibraryOptions()
        options.bipolar = true
        options.frames = 64
        let applied = GeneratedOrigin(item: "knob-arc", options: options).applied(to: LibraryOptions())
        #expect(applied.bipolar && applied.frames == 64)
    }
}
