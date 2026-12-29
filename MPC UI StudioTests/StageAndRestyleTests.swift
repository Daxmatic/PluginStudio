import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct StageAndRestyleTests {

    private func temp(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mpcstudio-\(name)-\(UUID().uuidString)")
    }

    private func make(_ id: String, _ options: LibraryOptions = LibraryOptions()) throws -> GeneratedComponent {
        let item = try #require(ComponentLibrary.items.first { $0.id == id })
        return try #require(item.make(.glowOnNight, options))
    }

    // MARK: Stage readability

    /// A page with one name label at `height` px in `colour`.
    private func skinWithLabel(height: Double, colour: String) throws -> (SkinDocument, AppModel) {
        let skin = SkinDocument.blank(in: temp("stage"), background: "ff000000")
        var options = LibraryOptions(); options.origin = CGPoint(x: 100, y: 100)
        skin.addComponent(try make("label-name", options))
        let label = try #require(skin.currentTab?.nodes.first { $0.type == "Label" })
        skin.setData(at: [.key("textStyle"), .key("font"), .key("height")], .double(height), on: label)
        skin.setData(at: [.key("textStyle"), .key("colour")], .string(colour), on: label)
        let model = AppModel()
        model.theme = .glowOnNight
        model.setPreviewSkin(skin, folder: skin.folder)
        return (skin, model)
    }

    @Test func smallOrDimTextIsFlaggedAgainstTheStageLimits() throws {
        let (skin, _) = try skinWithLabel(height: 24, colour: "ff777777")
        let tab = try #require(skin.currentTab)
        let issues = SkinLinter.lint(tab: tab, folder: skin.folder, stage: .standard)
        #expect(issues.contains { $0.message.contains("stage minimum of 30") })
        #expect(issues.contains { $0.message.contains("stage text") })
        // The same text passes when the limits are relaxed to the SDK's.
        let relaxed = StageReadability(minTextPixels: 22, minContrast: 4.5)
        #expect(SkinLinter.lint(tab: tab, folder: skin.folder, stage: relaxed).isEmpty)
    }

    @Test func textOnALightCardIsJudgedAgainstTheCardNotTheDarkPage() throws {
        // A dark page with two light cards: one filled with a colour, one a picture. White text sits on both.
        let skin = SkinDocument.blank(in: temp("card"), background: "ff000000")
        let picture = try #require(AssetRenderer.render(width: 200, height: 80) { ctx in
            ctx.setFillColor(RGBA(0xE8E8E8).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 80))
        })
        try AssetWriter.write(["studio/card.png": try #require(AssetRenderer.png(picture))], into: skin.folder)
        func card(_ data: [(String, JSON)], at x: CGFloat) -> JSON {
            EntryBuilder.entry(name: "Card", type: "Image", data: .object(JSONObject(pairs: data)),
                               rect: CGRect(x: x, y: 60, width: 300, height: 160), parameter: nil, focusable: false)
        }
        skin.addComponent(GeneratedComponent(entries: [
            card([("colour", .string("ffeeeeee"))], at: 80),
            card([("image", .string("studio/card.png"))], at: 400)
        ]))
        for x in [100.0, 420.0] {
            var options = LibraryOptions(); options.origin = CGPoint(x: x, y: 100)
            skin.addComponent(try make("label-name", options))
        }
        for label in skin.currentTab?.nodes.filter({ $0.type == "Label" }) ?? [] {
            skin.setData(at: [.key("textStyle"), .key("colour")], .string("ffffffff"), on: label)
        }
        let model = AppModel()
        model.theme = .glowOnNight
        model.setPreviewSkin(skin, folder: skin.folder)

        // Against the black page white text would pass; against the cards it can't be read, and the check says so.
        let tab = try #require(skin.currentTab)
        let flagged = SkinLinter.lint(tab: tab, folder: skin.folder, stage: .standard).filter { $0.message.contains("contrast") }
        #expect(flagged.count == 2)
        for label in tab.nodes.filter({ $0.type == "Label" }) {
            #expect(model.colour(behind: label, in: skin).luminance > 0.7)
        }

        // The fix makes the text dark, not lighter.
        #expect(model.fixStageReadability().recoloured == 2)
        for label in skin.currentTab?.nodes.filter({ $0.type == "Label" }) ?? [] {
            let colour = try #require(RGBA.fromARGB(label.data["textStyle"]?["colour"]?.stringValue))
            #expect(colour.luminance < 0.2)
        }
        let after = SkinLinter.lint(tab: try #require(skin.currentTab), folder: skin.folder, stage: .standard)
        #expect(!after.contains { $0.message.contains("contrast") })
    }

    @Test func fixingBringsTextUpToTheMinimumsAsOneUndoStep() throws {
        // 20 px is below every stage minimum the app allows (the SDK's 22 is the lowest). The model uses the
        // stage limits saved in this Mac's preferences, which the user may have changed, so expect those.
        let (skin, model) = try skinWithLabel(height: 20, colour: "ff777777")
        let stage = model.stage
        let before = try #require(skin.currentTab?.nodes.first { $0.type == "Label" })
        let dim = RGBA.contrast(try #require(RGBA.fromARGB("ff777777")), try #require(RGBA.fromARGB("ff000000"))) < stage.minContrast

        let result = model.fixStageReadability()
        #expect(result.resized == 1 && result.recoloured == (dim ? 1 : 0))

        let after = try #require(skin.currentTab?.nodes.first { $0.type == "Label" })
        #expect(after.data["textStyle"]?["font"]?["height"]?.doubleValue == stage.minTextPixels)
        #expect(after.rect.height >= stage.minTextPixels && after.rect.width >= before.rect.width)   // the box fits the text
        #expect(SkinLinter.lint(tab: try #require(skin.currentTab), folder: skin.folder, stage: stage).isEmpty)

        skin.undo()
        let restored = try #require(skin.currentTab?.nodes.first { $0.type == "Label" })
        #expect(restored.data["textStyle"]?["font"]?["height"]?.doubleValue == 20)
        #expect(restored.rect == before.rect)

        // Nothing left to fix the second time round.
        _ = model.fixStageReadability()
        #expect(model.fixStageReadability() == (0, 0))
    }

    @Test func aGrownBoxStaysInsideItsRow() {
        let box = CGRect(x: 100, y: 120, width: 200, height: 30)
        let row = CGRect(x: 80, y: 100, width: 260, height: 70)
        let grown = StageFix.grownBox(box, from: 20, to: 40, limit: row)
        #expect(grown.maxX <= row.maxX + 0.01 && grown.maxY <= row.maxY + 0.01 && grown.minY >= row.minY)
        #expect(grown.height >= 50 || grown.height >= box.height)
        // Larger text never shrinks the box.
        #expect(StageFix.grownBox(box, from: 40, to: 20, limit: nil) == box)
    }

    @Test func stageSettingsPersistAndStayInRange() {
        let scratch = ScratchDefaults(prefix: "stage-test")
        defer { scratch.remove() }
        let defaults = scratch.defaults
        #expect(StageReadability.load(from: defaults) == .standard)
        StageReadability(minTextPixels: 36, minContrast: 4.5).save(to: defaults)
        #expect(StageReadability.load(from: defaults) == StageReadability(minTextPixels: 36, minContrast: 4.5))
        defaults.set(5.0, forKey: "stageMinTextPixels")
        #expect(StageReadability.load(from: defaults).minTextPixels == StageReadability.textRange.lowerBound)
    }

    // MARK: Swap everywhere

    /// Two uses of the shared component "knobBlock", bound to parameters 1 and 2, holding one film-strip knob.
    private func skinWithTwoUses() throws -> SkinDocument {
        let skin = SkinDocument.blank(in: temp("everywhere"))
        var knobOptions = LibraryOptions()
        knobOptions.parameter = nil; knobOptions.frames = 4; knobOptions.knobSize = 96
        let knob = try make("knob-arc", knobOptions)
        try AssetWriter.write(knob.assets, into: skin.folder)
        let definition = JSON.object(JSONObject(pairs: [("version", .int(2)), ("componentsData", .array(knob.entries))]))
        skin.edit { tree in
            tree.setValue(.array([.object(JSONObject(pairs: [("key", .string("knobBlock")), ("value", definition)]))]),
                          at: [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")])
        }
        for (x, parameter) in [(40.0, 1), (300.0, 2)] {
            skin.addComponent(GeneratedComponent(entries: [
                EntryBuilder.entry(name: "Block \(parameter)", type: "knobBlock", data: .object(JSONObject(pairs: [])),
                                   rect: CGRect(x: x, y: 60, width: 96, height: 96), parameter: parameter)
            ]))
        }
        return skin
    }

    @Test func swappingInsideASharedComponentRestylesEveryUse() async throws {
        let skin = try skinWithTwoUses()
        let model = AppModel()
        model.setPreviewSkin(skin, folder: skin.folder)

        let inner = try #require(skin.currentTab?.nodes.first { $0.depth > 0 })
        #expect(model.canSwapEverywhere(inner))
        #expect(model.uses(ofSharedDefinition: "knobBlock") == 2)
        let oldPaths = ComponentCapture.imagePaths(in: inner.data)

        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-cap" })
        model.swapEverywhere(inner, with: item)
        // The work runs in the background; wait for the definition to change.
        for _ in 0..<100 {
            if let node = skin.currentTab?.nodes.first(where: { $0.depth > 0 }),
               ComponentCapture.imagePaths(in: node.data) != oldPaths { break }
            try await Task.sleep(for: .milliseconds(50))
        }

        let knobs = try #require(skin.currentTab?.nodes.filter { $0.depth > 0 })
        #expect(knobs.count == 2)                                                // both uses changed…
        #expect(Set(knobs.map { ComponentCapture.imagePaths(in: $0.data) }).count == 1)
        #expect(ComponentCapture.imagePaths(in: knobs[0].data) != oldPaths)
        // …each keeping its own parameter: the uses still remap Data, and the new knob reads Data.
        #expect(skin.currentTab?.nodes.filter { $0.depth == 0 }.map(\.handle) == ["Parameter 1", "Parameter 2"])
        #expect(knobs.allSatisfy { $0.data["handleName"]?.stringValue == "Data" })
        #expect(knobs.allSatisfy { abs($0.rect.width - 96) < 1 })                // and the old size
        for path in ComponentCapture.imagePaths(in: knobs[0].data) {
            #expect(FileManager.default.fileExists(atPath: skin.folder.appending(path: path).path))
        }
        skin.undo()
        let reverted = try #require(skin.currentTab?.nodes.first { $0.depth > 0 })
        #expect(ComponentCapture.imagePaths(in: reverted.data) == oldPaths)
    }

    @Test func aSavedComponentCanRestyleASharedComponentToo() throws {
        // Save a one-knob component from another skin.
        let source = SkinDocument.blank(in: temp("saved-source"))
        var o = LibraryOptions(); o.parameter = 0; o.frames = 4
        let made = try make("knob-ring", o)
        try AssetWriter.write(made.assets, into: source.folder)
        source.addComponent(made)
        // A throwaway store, so the test never touches the real My Components library.
        let store = ComponentStore(root: temp("saved-store"))
        source.selection = Set(source.currentTab?.nodes.map(\.id) ?? [])
        let saved = try store.save(name: "Ring", from: source, nodes: source.selectedNodes)

        let skin = try skinWithTwoUses()
        let model = AppModel(components: store)
        model.setPreviewSkin(skin, folder: skin.folder)
        let inner = try #require(skin.currentTab?.nodes.first { $0.depth > 0 })
        let oldPaths = ComponentCapture.imagePaths(in: inner.data)

        model.swapEverywhere(inner, with: saved)

        let knobs = try #require(skin.currentTab?.nodes.filter { $0.depth > 0 })
        #expect(knobs.count == 2)
        #expect(ComponentCapture.imagePaths(in: knobs[0].data) != oldPaths)
        // It now reads the component's Data handle, with no fixed parameter and no leftover remap.
        #expect(knobs.allSatisfy { $0.data["handleName"]?.stringValue == "Data" })
        #expect(knobs.allSatisfy { ComponentCapture.parameterHandles(in: [$0.data]).isEmpty })
        // Each use keeps its own parameter.
        #expect(skin.currentTab?.nodes.filter { $0.depth == 0 }.map(\.handle) == ["Parameter 1", "Parameter 2"])
        skin.undo()
        #expect(ComponentCapture.imagePaths(in: try #require(skin.currentTab?.nodes.first { $0.depth > 0 }).data) == oldPaths)
    }

    @Test func aWidgetInsideASharedComponentCanBeSavedOnItsOwn() throws {
        let skin = try skinWithTwoUses()
        let inner = try #require(skin.currentTab?.nodes.first { $0.depth > 0 })
        let store = ComponentStore(root: temp("inner-store"))

        // Used to fail with "Select one or more widgets with fixed positions first…".
        let saved = try store.save(name: "Inner knob", from: skin, nodes: [inner])
        #expect(abs(saved.size.width - inner.rect.width) < 1)

        // Dropped into another skin it is a plain knob with a parameter of its own.
        let target = SkinDocument.blank(in: temp("inner-target"))
        let generated = try store.instantiate(saved, at: CGPoint(x: 50, y: 50), in: target)
        try AssetWriter.write(generated.assets, into: target.folder)
        target.addComponent(generated)
        let nodes = try #require(target.currentTab?.nodes)
        #expect(nodes.count == 1 && nodes[0].type == "Knob")
        #expect(nodes[0].handle == "Parameter 0")
        #expect(nodes[0].depth == 0 && abs(nodes[0].rect.width - inner.rect.width) < 1)

        // An empty selection still says what to do.
        #expect(throws: ComponentStoreError.self) { try store.save(name: "x", from: skin, nodes: []) }
    }
}
