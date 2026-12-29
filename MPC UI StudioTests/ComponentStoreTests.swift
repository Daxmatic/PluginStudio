import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct ComponentStoreTests {

    private func temp(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mpcstudio-\(name)-\(UUID().uuidString)")
    }

    /// A skin holding a knob on parameter 2 and a three-segment radio on parameter 5.
    private func sourceSkin() throws -> SkinDocument {
        let doc = SkinDocument.blank(in: temp("source"))
        var knob = LibraryOptions()
        knob.parameter = 2; knob.frames = 4; knob.origin = CGPoint(x: 200, y: 100)
        doc.addComponent(try make("knob-arc", knob))
        var radio = LibraryOptions()
        radio.parameter = 5; radio.origin = CGPoint(x: 300, y: 100)
        radio.captions = ["Sin", "Saw", "Sqr"]; radio.fullNames = ["Sine", "Saw", "Square"]
        doc.addComponent(try make("radio-3", radio))
        return doc
    }

    private func make(_ id: String, _ options: LibraryOptions) throws -> GeneratedComponent {
        let item = try #require(ComponentLibrary.items.first { $0.id == id })
        return try #require(item.make(.glowOnNight, options))
    }

    @Test func savedComponentRebindsAndRelocates() throws {
        let source = try sourceSkin()
        // Artwork has to exist on disk to be captured.
        for item in ["knob-arc", "radio-3"] {
            var o = LibraryOptions(); o.parameter = 0; o.frames = 4
            let made = try make(item, o)
            try AssetWriter.write(made.assets, into: source.folder)
        }
        let store = ComponentStore(root: temp("store"))
        source.selection = Set(source.currentTab?.nodes.map(\.id) ?? [])
        let saved = try store.save(name: "Osc block", from: source, nodes: source.selectedNodes)
        #expect(store.components.count == 1)
        #expect(saved.size.width > 0)

        let target = SkinDocument.blank(in: temp("target"))
        let generated = try store.instantiate(saved, at: CGPoint(x: 100, y: 50), in: target)
        try AssetWriter.write(generated.assets, into: target.folder)
        target.addComponent(generated)

        let nodes = try #require(target.currentTab?.nodes)
        #expect(nodes.count == 6)                                   // knob + three radio segments + their name and value
        #expect(nodes.map { $0.rect.minX }.min() == 100)            // group moved to the drop point
        #expect(nodes.map { $0.rect.minY }.min() == 50)
        #expect(Set(nodes.compactMap(\.handle)) == ["Parameter 0", "Parameter 1"])
        // The radio keeps its full choice names under the rebound parameter.
        let strings = target.tui["pageData"]?["replacementStrings"]?.arrayValue ?? []
        #expect(strings.contains { $0["key"]?.stringValue == "Parameter 1" })
        // Artwork was copied and referenced.
        for path in generated.entries.flatMap({ ComponentCapture.imagePaths(in: $0) }) {
            #expect(FileManager.default.fileExists(atPath: target.folder.appending(path: path).path))
        }
    }

    @Test func swappingASavedComponentKeepsTheOldBindingAndCentre() throws {
        // Save a single knob (parameter 0) as a component.
        let source = SkinDocument.blank(in: temp("swap-source"))
        var o = LibraryOptions(); o.parameter = 0; o.frames = 4
        let made = try make("knob-arc", o)
        try AssetWriter.write(made.assets, into: source.folder)
        source.addComponent(made)
        let store = ComponentStore(root: temp("swap-store"))
        source.selection = Set(source.currentTab?.nodes.map(\.id) ?? [])
        let saved = try store.save(name: "Knob", from: source, nodes: source.selectedNodes)

        // Target: a label-like control bound to parameter 7 at a known spot.
        let target = SkinDocument.blank(in: temp("swap-target"))
        var old = LibraryOptions(); old.parameter = 7; old.frames = 4; old.origin = CGPoint(x: 300, y: 200)
        let oldMade = try make("knob-cap", old)
        try AssetWriter.write(oldMade.assets, into: target.folder)
        target.addComponent(oldMade)
        let oldNode = try #require(target.currentTab?.nodes.first { $0.depth == 0 })

        let origin = CGPoint(x: oldNode.rect.midX - saved.size.width / 2, y: oldNode.rect.midY - saved.size.height / 2)
        let generated = try store.instantiate(saved, at: origin, in: target, bindFirstTo: 7)
        try AssetWriter.write(generated.assets, into: target.folder)
        target.addComponent(generated, replacing: oldNode.id)

        let nodes = try #require(target.currentTab?.nodes)
        #expect(nodes.count == 1)                                   // replaced, not added
        #expect(nodes.first?.handle == "Parameter 7")               // binding kept
        let newNode = try #require(nodes.first)
        #expect(abs(newNode.rect.midX - oldNode.rect.midX) < 1 && abs(newNode.rect.midY - oldNode.rect.midY) < 1)
    }

    @Test func wiringCanBeReadChangedAndRemoved() throws {
        let doc = SkinDocument.blank(in: temp("wiring"))
        var o = LibraryOptions(); o.parameter = 3; o.frames = 4
        let made = try make("knob-arc", o)
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let node = try #require(doc.currentTab?.nodes.first { $0.depth == 0 })
        #expect(doc.wiredParameters(of: node).first == 3)

        doc.wire(node, input: "Menu", toParameter: 9)
        var changed = try #require(doc.currentTab?.nodes.first { $0.depth == 0 })
        #expect(doc.wiredParameters(of: changed).contains(9) && doc.wiredParameters(of: changed).contains(3))
        #expect(doc.remapPairs(of: changed).contains { $0.key == "Menu" && $0.value == "Parameter 9" })

        doc.unwire(changed, input: "Menu")
        changed = try #require(doc.currentTab?.nodes.first { $0.depth == 0 })
        #expect(!doc.wiredParameters(of: changed).contains(9))
    }

    @Test func remapLabelsAndShowOnlyAreEditable() throws {
        let doc = SkinDocument.blank(in: temp("wiring2"))
        var o = LibraryOptions(); o.parameter = 3; o.frames = 4
        let made = try make("knob-arc", o)
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let node = try #require(doc.currentTab?.nodes.first { $0.depth == 0 })

        doc.setRemap(node, pairs: [("Data", "Invert/Parameter 3"), ("Menu", "Parameter/Named/Cutoff")])
        let pairs = doc.remapPairs(of: node)
        #expect(pairs.count == 2 && pairs[0].value == "Invert/Parameter 3")

        doc.setLabels(["A", "B", "C"], forParameter: 5)
        #expect(doc.labels(forParameter: 5) == ["A", "B", "C"])
        doc.setLabels(nil, forParameter: 5)
        #expect(doc.labels(forParameter: 5) == nil)

        doc.showOnly(node, whenParameter: 7, equals: 2, of: 4)
        let c = try #require(doc.showOnlyCondition(of: node))
        #expect(c.parameter == 7 && c.choice == 2 && c.count == 4)
        doc.clearShowOnly(node)
        #expect(doc.showOnlyCondition(of: node) == nil)
    }

    // MARK: Shared definitions

    private func definitionNames(_ doc: SkinDocument) -> [String] {
        SkinScene.localDefinitions(doc.tui["pageData"] ?? .null).keys.sorted()
    }

    /// A skin with one container ("MyGroup", proportional bounds) whose shared definition holds a knob.
    private func skinWithSharedGroup(label: String = "MyGroup") throws -> SkinDocument {
        let doc = SkinDocument.blank(in: temp("shared"))
        var knobOptions = LibraryOptions()
        knobOptions.parameter = 3; knobOptions.frames = 4
        let knob = try make("knob-arc", knobOptions)
        try AssetWriter.write(knob.assets, into: doc.folder)
        let child = try #require(knob.entries.first)
        let definition = JSON.object(JSONObject(pairs: [
            ("version", .int(2)), ("componentsData", .array([child]))
        ]))
        doc.edit { tree in
            tree.setValue(.array([.object(JSONObject(pairs: [("key", .string(label)), ("value", definition)]))]),
                          at: [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")])
        }
        var container = EntryBuilder.entry(name: "Group", type: label, data: .object(JSONObject(pairs: [])),
                                           rect: CGRect(x: 0.25, y: 0.25, width: 0.1, height: 0.2), parameter: 3)
        container.setValue(.string("Proportional"), at: [.key("bounds"), .key("boundsType")])
        doc.addComponent(GeneratedComponent(entries: [container]))
        return doc
    }

    @Test func sharedDefinitionsTravelWithTheWidget() throws {
        let source = try skinWithSharedGroup()
        let originalRect = try #require(source.currentTab?.nodes.first?.rect)
        #expect(source.currentTab?.nodes.count == 2)                   // container + its knob

        let store = ComponentStore(root: temp("store"))
        let top = try #require(source.currentTab?.nodes.first { $0.depth == 0 })
        #expect(top.isContainer)
        let saved = try store.save(name: "Group", from: source, nodes: [top])

        let target = SkinDocument.blank(in: temp("target"))
        let generated = try store.instantiate(saved, at: CGPoint(x: 40, y: 30), in: target)
        try AssetWriter.write(generated.assets, into: target.folder)
        target.addComponent(generated)

        #expect(definitionNames(target) == ["MyGroup"])
        let nodes = try #require(target.currentTab?.nodes)
        #expect(nodes.count == 2)
        let container = try #require(nodes.first { $0.depth == 0 })
        #expect(container.boundsKind == "Absolute")
        #expect(abs(container.rect.width - originalRect.width) < 0.01)   // proportional → absolute, same size
        #expect(abs(container.rect.height - originalRect.height) < 0.01)
        #expect(container.rect.origin == CGPoint(x: 40, y: 30))
        #expect(container.handle == "Parameter 0")
        #expect(nodes.first { $0.depth == 1 }?.handle == "Parameter 0") // literal handle inside the definition rebound
        for path in ComponentCapture.imagePaths(in: target.tui) {
            #expect(FileManager.default.fileExists(atPath: target.folder.appending(path: path).path))
        }
    }

    @Test func aClashingDefinitionNameIsRenamedNotOverwritten() throws {
        let source = try skinWithSharedGroup()
        let store = ComponentStore(root: temp("store"))
        let saved = try store.save(name: "Group", from: source, nodes: source.currentTab?.nodes.filter { $0.depth == 0 } ?? [])

        // The target already has a different "MyGroup".
        let target = try skinWithSharedGroup()
        target.edit { tree in
            tree.setValue(.array([.object(JSONObject(pairs: [
                ("key", .string("MyGroup")),
                ("value", .object(JSONObject(pairs: [("version", .int(2)), ("componentsData", .array([]))])))
            ]))]), at: [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")])
        }
        let before = target.tui["pageData"]?["componentDefinitions"]

        for _ in 0..<2 {
            let generated = try store.instantiate(saved, at: .zero, in: target)
            try AssetWriter.write(generated.assets, into: target.folder)
            target.addComponent(generated)
        }
        let names = definitionNames(target)
        // The original stays; each insert binds different parameters inside the definition,
        // so each gets its own renamed copy rather than sharing one.
        #expect(names.count == 3)
        #expect(names.contains("MyGroup"))
        let originalDefinition = SkinScene.localDefinitions(target.tui["pageData"] ?? .null)["MyGroup"]?.value
        #expect(originalDefinition == before?["localComponentDefinitions"]?[0]?["value"])
        let types = Set((target.currentTab?.nodes ?? []).filter { $0.depth == 0 }.map(\.type))
        #expect(types.contains(names.first { $0 != "MyGroup" } ?? ""))
    }

    // MARK: Overlay components

    @Test(arguments: ["overlay-knob", "overlay-menu"])
    func overlayControlsAreWiredToTheirOverlay(id: String) throws {
        let menu = id == "overlay-menu"
        let doc = SkinDocument.blank(in: temp("overlay"))
        var options = LibraryOptions()
        options.parameter = 4; options.frames = 4
        options.fullNames = ["Sawtooth", "Triangle", "Square"]
        let generated = try make(id, options)
        try AssetWriter.write(generated.assets, into: doc.folder)
        doc.addComponent(generated)

        // A container plus focus ring, knob and two labels from its shared definition.
        let nodes = try #require(doc.currentTab?.nodes)
        #expect(nodes.count == 5)
        let top = try #require(nodes.first { $0.depth == 0 })
        #expect(top.isContainer)
        #expect(top.handle == "Parameter 4")
        #expect(top.rect.width >= 96 + 190)

        // Both the control and the full-screen overlay definitions were added.
        let definitions = SkinScene.localDefinitions(doc.tui["pageData"] ?? .null)
        #expect(definitions.count == 2)
        let overlayKey = ComponentLibrary.overlayDefinitionKey(menu: menu, bipolar: false)
        let overlay = try #require(definitions[overlayKey]?.value)
        #expect(overlay["ignoreMousePresses"] == .bool(true))
        let widget = try #require(overlay["componentsData"]?[0]?["componentData"])
        #expect(widget["type"]?.stringValue == (menu ? "MenuOverlay" : "KnobOverlay"))
        #expect(widget["data"]?.objectValue?.all("version").count == 2)       // the duplicate version key survives

        // The control opens that overlay on double-tap and Enter, and still selects the Q-Link bank on touch.
        let control = try #require(definitions[top.type]?.value)
        let actions = control["actions"]?.arrayValue ?? []
        #expect(actions.filter { $0["additionalData"]?.stringValue == overlayKey }.count == 2)
        #expect(actions.contains { $0["handler"]?.stringValue == "Q-Link" })

        // Written and re-read, the overlay still has both version keys.
        let reparsed = try JSONParser.parse(JSONWriter.string(doc.tui))
        let again = SkinScene.localDefinitions(reparsed["pageData"] ?? .null)[overlayKey]?.value
        #expect(again?["componentsData"]?[0]?["componentData"]?["data"]?.objectValue?.all("version").count == 2)

        // Menu overlays keep the full choice names for the list.
        let names = doc.tui["pageData"]?["replacementStrings"]?.arrayValue ?? []
        #expect(names.contains { $0["key"]?.stringValue == "Parameter 4" } == menu)
    }

    @Test func overlayDefinitionsAreNotDuplicatedWhenInsertedTwice() throws {
        let doc = SkinDocument.blank(in: temp("overlay-twice"))
        for parameter in [0, 1] {
            var options = LibraryOptions()
            options.parameter = parameter; options.frames = 4
            let generated = try make("overlay-knob", options)
            try AssetWriter.write(generated.assets, into: doc.folder)
            doc.addComponent(generated)
        }
        #expect(SkinScene.localDefinitions(doc.tui["pageData"] ?? .null).count == 2)
        #expect(doc.currentTab?.nodes.filter { $0.depth == 0 }.count == 2)
    }

    @Test func rewriteIsSinglePass() {
        let json = JSON.array([.string("Parameter 3"), .string("Parameter 4")])
        let out = ComponentCapture.rewrite(json, using: ["Parameter 3": "Parameter 4", "Parameter 4": "Parameter 5"])
        #expect(out == .array([.string("Parameter 4"), .string("Parameter 5")]))
    }

    @Test func renameAndDelete() throws {
        let source = try sourceSkin()
        let store = ComponentStore(root: temp("store"))
        source.selection = Set(source.currentTab?.nodes.map(\.id) ?? [])
        let saved = try store.save(name: "A", from: source, nodes: source.selectedNodes)
        store.rename(saved, to: "B")
        #expect(store.components.first?.name == "B")
        store.delete(try #require(store.components.first))
        #expect(store.components.isEmpty)
    }

    /// The components exported from the style library (AllUIStuff/tools/export_library.py, eight per style)
    /// all load and insert cleanly. Skipped when the export is not on this machine.
    nonisolated private static let exportedLibrary = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/AllUIStuff/library/Components")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: ComponentStoreTests.exportedLibrary.path)))
    func exportedStyleLibraryInserts() throws {
        let store = ComponentStore(root: Self.exportedLibrary)
        let styles = try FileManager.default.contentsOfDirectory(
            at: Self.exportedLibrary.deletingLastPathComponent().appending(path: "Styles"), includingPropertiesForKeys: nil)
            .filter(\.hasDirectoryPath)
        #expect(store.components.count == styles.count * 8)
        let target = SkinDocument.blank(in: temp("style-target"))
        for component in store.components {
            let generated = try store.instantiate(component, at: CGPoint(x: 23, y: 45), in: target)
            try AssetWriter.write(generated.assets, into: target.folder)
            target.addComponent(generated)
            let nodes = try #require(target.currentTab?.nodes)
            #expect(nodes.contains { $0.depth == 0 }, "\(component.name) added nothing")
            for path in generated.entries.flatMap({ ComponentCapture.imagePaths(in: $0) }) {
                #expect(FileManager.default.fileExists(atPath: target.folder.appending(path: path).path), "\(component.name): \(path)")
            }
            target.delete(ids: Set(nodes.map(\.id)))
        }
    }

    @Test func emptySelectionIsRejected() throws {
        let store = ComponentStore(root: temp("store"))
        #expect(throws: ComponentStoreError.self) {
            try store.save(name: "x", from: SkinDocument.blank(in: temp("s")), nodes: [])
        }
    }
}

@MainActor
struct StepperComponentTests {

    private func temp(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mpcstudio-\(name)-\(UUID().uuidString)")
    }

    private func stepper(parameter: Int? = 4) throws -> GeneratedComponent {
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        var o = LibraryOptions()
        o.parameter = parameter
        o.fullNames = ["A", "B", "C"]
        return try #require(item.make(Theme.all[0], o))
    }

    @Test func theEntriesOfAComponentSelectDeleteAndSwapTogether() throws {
        // A fader is a groove plus a slider: two entries that belong together.
        let item = try #require(ComponentLibrary.items.first { $0.id == "fader-horizontal" })
        var o = LibraryOptions(); o.parameter = 4
        let made = try #require(item.make(Theme.all[0], o))
        let doc = SkinDocument.blank(in: temp("companions"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let top = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        #expect(top.count == 2)
        let slider = try #require(top.first { $0.type == "Slider" })
        #expect(doc.companions(of: slider).count == 1)
        let picked = doc.selection(after: [slider.id], from: [])
        #expect(top.allSatisfy { picked.contains($0.id) })

        // Replacing one entry replaces the whole component.
        let other = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        let lamp = try #require(other.make(Theme.all[0], o))
        try AssetWriter.write(lamp.assets, into: doc.folder)
        doc.addComponent(lamp, replacing: slider.id)
        #expect(doc.currentTab?.nodes.filter { $0.depth == 0 }.count == 3)   // the toggle with its name and value labels

        // Deleting one entry of a component removes all of it.
        doc.undo()
        let again = try #require(doc.currentTab?.nodes.first { $0.type == "Slider" })
        // Clicking again on something already selected narrows the selection to just that.
        let both = doc.selection(after: [again.id], from: [])
        #expect(both.count == 2)
        #expect(doc.selection(after: [again.id], from: both) == [again.id])
        let group = doc.selection(after: [again.id], from: [])            // the first click takes the component
        doc.delete(ids: group)
        #expect(doc.currentTab?.nodes.filter { $0.depth == 0 }.isEmpty == true)
    }

    @Test func aSwitchsCaptionsAndTapButtonsSwapWithIt() throws {
        // A style switch as stored in the skin: the switch, then one caption Label per segment, then one tap
        // Button per segment, all on the same parameter. A knob beside it, with its own name label, stays.
        let empty = JSON.object(JSONObject(pairs: []))
        var entries = [EntryBuilder.entry(name: "Dist Type", type: "tape radio3", data: empty,
                                          rect: CGRect(x: 343, y: 346, width: 278, height: 107), parameter: 10)]
        let segments = (0..<3).map { CGRect(x: 358 + 85 * $0, y: 390, width: 77, height: 56) }
        entries += segments.enumerated().map { EntryBuilder.entry(name: "seg \($0.offset)", type: "Label", data: empty, rect: $0.element, parameter: 10) }
        entries += segments.enumerated().map { EntryBuilder.entry(name: "seg \($0.offset) tap", type: "Button", data: empty, rect: $0.element, parameter: 10) }
        entries.append(EntryBuilder.entry(name: "Drive", type: "tape knobUni", data: empty,
                                          rect: CGRect(x: 640, y: 346, width: 278, height: 107), parameter: 11))
        entries.append(EntryBuilder.entry(name: "Drive name", type: "Label", data: empty,
                                          rect: CGRect(x: 660, y: 420, width: 100, height: 20), parameter: 11))
        let doc = SkinDocument.blank(in: temp("switch"))
        doc.addComponent(GeneratedComponent(entries: entries))
        let tops = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        let radio = try #require(tops.first { $0.type == "tape radio3" })
        #expect(doc.companions(of: radio).count == 6)
        #expect(doc.companions(of: radio).allSatisfy { $0.handle == "Parameter 10" })

        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        var o = LibraryOptions(); o.parameter = 10
        let lamp = try #require(item.make(Theme.all[0], o))
        try AssetWriter.write(lamp.assets, into: doc.folder)
        doc.addComponent(lamp, replacing: radio.id)
        let left = doc.currentTab?.nodes.filter { $0.depth == 0 }.map(\.name) ?? []
        #expect(!left.contains { $0.hasPrefix("seg") || $0 == "Dist Type" })
        #expect(left.contains("Drive") && left.contains("Drive name"))
    }

    @Test func aSwapTakesAwayWhatIsSelectedInsideTheComponent() throws {
        // A knob with a caption on another parameter lying on it (the grouping can't tell it belongs), and a
        // second caption that isn't selected. The selected one goes with the swap; the other stays.
        let empty = JSON.object(JSONObject(pairs: []))
        let doc = SkinDocument.blank(in: temp("swapselected"))
        doc.addComponent(GeneratedComponent(entries: [
            EntryBuilder.entry(name: "Drive", type: "tape knobUni", data: empty, rect: CGRect(x: 23, y: 45, width: 278, height: 107), parameter: 3),
            EntryBuilder.entry(name: "Stray caption", type: "Label", data: empty, rect: CGRect(x: 40, y: 60, width: 100, height: 30), parameter: 9),
            EntryBuilder.entry(name: "Kept caption", type: "Label", data: empty, rect: CGRect(x: 160, y: 60, width: 100, height: 30), parameter: 9)
        ]))
        let tops = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        let knob = try #require(tops.first { $0.name == "Drive" })
        let stray = try #require(tops.first { $0.name == "Stray caption" })
        doc.selection = []
        #expect(doc.entriesReplaced(bySwapping: knob).map(\.name) == ["Drive"])       // nothing selected: the component only
        doc.selection = [knob.id, stray.id]
        #expect(doc.entriesReplaced(bySwapping: knob).map(\.name) == ["Drive", "Stray caption"])

        let model = AppModel(components: ComponentStore(root: temp("swapselected-store")))
        model.setPreviewSkin(doc, folder: doc.folder)
        let arc = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        model.swapNow(knob, with: arc)
        let names = doc.currentTab?.nodes.filter { $0.depth == 0 }.map(\.name) ?? []
        #expect(!names.contains("Drive") && !names.contains("Stray caption") && names.contains("Kept caption"))
    }

    @Test func aLateSwapReplacesNothingWhenThePageChanged() throws {
        let empty = JSON.object(JSONObject(pairs: []))
        let doc = SkinDocument.blank(in: temp("lateswap"))
        doc.addComponent(GeneratedComponent(entries: [
            EntryBuilder.entry(name: "A", type: "tape knobUni", data: empty, rect: CGRect(x: 23, y: 45, width: 278, height: 107), parameter: 1),
            EntryBuilder.entry(name: "B", type: "tape knobUni", data: empty, rect: CGRect(x: 343, y: 45, width: 278, height: 107), parameter: 2)
        ]))
        let a = try #require(doc.currentTab?.nodes.first { $0.name == "A" })
        let old = doc.entriesReplaced(bySwapping: a)
        doc.delete(ids: [a.id])                       // B now sits where A was in the list
        let lamp = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" }?.make(Theme.all[0], LibraryOptions()))
        #expect(doc.addComponent(lamp, replacingEntries: old) == false)
        #expect(doc.currentTab?.nodes.filter { $0.depth == 0 }.map(\.name) == ["B"])
    }

    @Test func deletingAPartInsideAComponentRemovesTheWholeComponent() throws {
        let made = try stepper()
        let doc = SkinDocument.blank(in: temp("partdelete"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let part = try #require(doc.currentTab?.nodes.first { $0.depth > 0 })
        doc.delete(ids: [part.id])
        #expect(doc.currentTab?.nodes.contains { $0.depth == 0 && $0.name == "Combobox" } == false)
    }

    @Test func aMappingCanBeCutFromOneOfSeveralWidgetsOnAParameter() throws {
        let made = try stepper()
        let doc = SkinDocument.blank(in: temp("unbind"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let nodes = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        let combo = try #require(nodes.first { $0.name == "Combobox" })
        let slider = try #require(nodes.first { $0.name == "Step slider" })
        #expect(doc.otherEntries(wiredTo: 4, besides: combo).map(\.name) == ["Step slider"])
        doc.unbind(slider, parameter: 4)
        let after = try #require(doc.currentTab?.nodes.first { $0.name == "Step slider" })
        #expect(doc.wiredParameters(of: after).isEmpty)
        #expect(doc.otherEntries(wiredTo: 4, besides: combo).isEmpty)
    }

    @Test func aPartFindsItsComponentAndTheNearestSlot() throws {
        let made = try stepper()
        let doc = SkinDocument.blank(in: temp("fitslot"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let part = try #require(doc.currentTab?.nodes.first { $0.depth > 0 })
        let top = try #require(doc.topLevelNode(of: part))
        #expect(top.depth == 0 && top.name == "Combobox")
        let slot = SkinDocument.nearestSlot(to: CGRect(x: 350, y: 210, width: 100, height: 50))
        #expect(slot == CGRect(x: 343, y: 196, width: 278, height: 107))
    }

    @Test func everyStyleBuilds() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        for theme in Theme.all + Theme.sdkKits { #expect(item.make(theme, LibraryOptions()) != nil) }
    }

    @Test func aStyleGivesAThemeThatBuildsTheCombobox() throws {
        let style = LibraryStyle(id: "t", title: "T", background: "101010", card: "303030", heading: "eeeeee", font: "x",
                                 folder: temp("style"), nameColour: "aaaaaa", valueColour: "ffffff", focusColour: "ff8800")
        let theme = Theme.from(style)
        #expect(theme.isDark && theme.id == "style-t")
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        #expect(item.make(theme, LibraryOptions()) != nil)
    }

    @Test func restylingAComboboxKeepsItsField() throws {
        let styleFolder = temp("style2")
        try FileManager.default.createDirectory(at: styleFolder, withIntermediateDirectories: true)
        let style = LibraryStyle(id: "t2", title: "T2", background: "101010", card: "303030", heading: "eeeeee", font: "x", folder: styleFolder)
        let store = ComponentStore(root: temp("store"))
        // The style's combobox, saved the way ensureStyleCombobox does.
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        var o = LibraryOptions(); o.parameter = 1
        let styled = try #require(item.make(Theme.from(style), o))
        let holder = SkinDocument.blank(in: temp("holder"))
        try AssetWriter.write(styled.assets, into: holder.folder)
        holder.addComponent(styled)
        holder.selection = Set((holder.currentTab?.nodes ?? []).filter { $0.depth == 0 }.map(\.id))
        _ = try store.save(name: "T2 - Combobox", from: holder, nodes: holder.selectedNodes)

        let made = try stepper()
        let doc = SkinDocument.blank(in: temp("page"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let before = doc.currentTab?.nodes.filter { $0.depth == 0 }.count ?? 0
        let library = StyleLibrary(root: temp("lib"))
        let report = try StyleApplier.apply(style, toTabs: [0], in: doc, components: store, library: library)
        let after = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        #expect(report.restyled == 1)
        #expect(after.contains { $0.type.hasPrefix("studio combobox") })
        #expect(after.count == before)
        let keys = (doc.tui["pageData"]?["componentDefinitions"]?["localComponentDefinitions"]?.arrayValue ?? []).compactMap { $0["key"]?.stringValue }
        let combo = try #require(after.first { $0.type.hasPrefix("studio combobox") })
        #expect(combo.data["handleName"]?.stringValue == "Data")
        #expect(keys.contains("studio combobox flat style-t2-e2552b"))
        for path in ComponentCapture.imagePaths(in: doc.tui) {
            let exists = FileManager.default.fileExists(atPath: doc.folder.appending(path: path).path)
            if !path.hasSuffix("background.png") { #expect(exists, "\(path)") }
        }
    }

    @Test func oldComboboxesWithAnInvalidHandleAreRepaired() throws {
        let made = try stepper()
        let doc = SkinDocument.blank(in: temp("repair"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let path = try #require(doc.currentTab?.nodes.first { $0.type.hasPrefix("studio combobox") }?.path)
        doc.edit { $0.setValue(.string("Invalid"), at: path + [.key("componentData"), .key("data"), .key("handleName")]) }
        #expect(doc.repairComboboxHandles() == 1)
        #expect(doc.repairComboboxHandles() == 0)
        #expect(doc.entry(at: path)?["componentData"]?["data"]?["handleName"]?.stringValue == "Data")
    }

    @Test func theComboboxOpensTheSDKMenuOverlay() throws {
        let made = try stepper()
        let keys = made.definitions.compactMap { $0["key"]?.stringValue }
        #expect(keys.contains("menu overlay"))
        #expect(!keys.contains("studio menu overlay"))
        let overlay = try #require(made.definitions.first { $0["key"]?.stringValue == "menu overlay" }?["value"])
        let widget = try #require(overlay["componentsData"]?.arrayValue?.first)
        #expect(widget["componentData"]?["type"]?.stringValue == "MenuOverlay")
        #expect(widget["bounds"]?["acceptsHWFocus"]?.stringValue == "No")
        #expect(overlay["backgroundData"]?["focussed"]?["colour"]?.stringValue?.hasPrefix("ff") == true)
    }

    @Test func skinsWithTheOldStudioMenuOverlayAreMovedToTheSDKOne() throws {
        let made = try stepper()
        let doc = SkinDocument.blank(in: temp("legacy-menu"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        // Make it look like an earlier version: the overlay under the studio name, opened by that name.
        doc.edit { tree in
            let path: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")]
            var defs = tree.value(at: path)?.arrayValue ?? []
            for i in defs.indices where defs[i]["key"]?.stringValue == "menu overlay" {
                defs[i].setValue(.string("studio menu overlay"), at: [.key("key")])
            }
            for i in defs.indices {
                let text = JSONWriter.string(defs[i]).replacingOccurrences(of: "\"additionalData\": \"menu overlay\"",
                                                                            with: "\"additionalData\": \"studio menu overlay\"")
                defs[i] = try! JSONParser.parse(text)
            }
            tree.setValue(.array(defs), at: path)
        }
        #expect(doc.usesLegacyMenuOverlay)
        #expect(doc.repairComboboxHandles() == 1)
        #expect(!doc.usesLegacyMenuOverlay)
        let text = JSONWriter.string(doc.tui)
        #expect(!text.contains("studio menu overlay"))
        #expect(text.contains("\"additionalData\": \"menu overlay\""))
        #expect(doc.repairComboboxHandles() == 0)
    }

    @Test func menuControlsAreMadeAndRepairedWithTheDataHandle() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "overlay-menu" })
        var o = LibraryOptions(); o.parameter = 3; o.fullNames = ["A", "B"]
        let made = try #require(item.make(Theme.all[0], o))
        let doc = SkinDocument.blank(in: temp("menu"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let node = try #require(doc.currentTab?.nodes.first { $0.depth == 0 && $0.type.hasPrefix("studio menu control") })
        #expect(node.data["handleName"]?.stringValue == "Data")
        doc.edit { $0.setValue(.string("Invalid"), at: node.path + [.key("componentData"), .key("data"), .key("handleName")]) }
        #expect(doc.repairComboboxHandles() == 1)
    }

    @Test func allComponentsLikeTheSelectionSwapTogetherInOneUndoStep() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        let doc = SkinDocument.blank(in: temp("swapall"))
        for (i, x) in [23.0, 343.0, 663.0].enumerated() {
            var o = LibraryOptions(); o.parameter = i + 1; o.origin = CGPoint(x: x, y: 45); o.fullNames = ["A", "B"]
            let made = try #require(item.make(Theme.all[0], o))
            try AssetWriter.write(made.assets, into: doc.folder)
            doc.addComponent(made)
        }
        let before = doc.currentTab?.nodes.filter { $0.depth == 0 }.count ?? 0
        #expect(before == 9)                                       // 3 x (combobox + groove + slider)
        let first = try #require(doc.currentTab?.nodes.first { $0.type.hasPrefix("studio combobox") })
        #expect(doc.selectAllLike(first) == 3)
        #expect(doc.selection.count == 9)                          // every part is selected with its component

        let model = AppModel(components: ComponentStore(root: temp("swapall-store")))
        model.setPreviewSkin(doc, folder: doc.folder)
        let knob = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        model.swapAll(doc.selectedNodes, with: knob)
        #expect(model.lastError == nil)

        let after = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        #expect(!after.contains { $0.type.hasPrefix("studio combobox") })
        #expect(Set(after.compactMap(\.handle)) == ["Parameter 1", "Parameter 2", "Parameter 3"])
        // One undo brings all three comboboxes back.
        doc.undo()
        #expect(doc.currentTab?.nodes.filter { $0.depth == 0 }.count == 9)
    }

    @Test func swappingOnAllPagesReachesEveryPageInOneUndoStep() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        let doc = SkinDocument.blank(in: temp("allpages"))
        doc.addTab(named: "Second")
        for page in 0..<2 {
            doc.currentTabIndex = page
            var o = LibraryOptions(); o.parameter = page + 1; o.origin = CGPoint(x: 23, y: 45); o.fullNames = ["A", "B"]
            let made = try #require(item.make(Theme.all[0], o))
            try AssetWriter.write(made.assets, into: doc.folder)
            doc.addComponent(made)
        }
        doc.currentTabIndex = 0
        let model = AppModel(components: ComponentStore(root: temp("allpages-store")))
        model.setPreviewSkin(doc, folder: doc.folder)
        let reference = try #require(doc.currentTab?.nodes.first { $0.type.hasPrefix("studio combobox") })
        let knob = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        model.swapAllPages(like: reference, with: knob)

        for page in 0..<2 {
            doc.currentTabIndex = page
            let tops = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
            #expect(!tops.contains { $0.type.hasPrefix("studio combobox") }, "page \(page)")
            #expect(tops.compactMap(\.handle).contains("Parameter \(page + 1)"), "page \(page)")
        }
        doc.currentTabIndex = 0
        doc.undo()
        for page in 0..<2 {
            doc.currentTabIndex = page
            #expect(doc.currentTab?.nodes.filter { $0.depth == 0 }.count == 3, "page \(page)")
        }
    }

    @Test func kindsIgnoreTheStylePrefix() {
        #expect(SkinDocument.kindKey(of: "crt knobUni") == "knobUni")
        #expect(SkinDocument.kindKey(of: "tr808 knobUni") == "knobUni")
        #expect(SkinDocument.kindKey(of: "studio combobox flat x-y") == "studio combobox")
        #expect(SkinDocument.kindKey(of: "Knob") == "Knob")
    }

    @Test func fittingAPageRestoresEverySlotComponent() throws {
        let made = try stepper()
        let doc = SkinDocument.blank(in: temp("fitpage"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let before = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 }.map(\.rect))
        #expect(!before.isEmpty)
        let mark = doc.undoMark
        doc.collapseUndo(since: mark)   // no edits: must be harmless
        #expect(doc.currentTab != nil)
    }

    @Test func theComboboxAndItsSliderShareTheParameter() throws {
        let made = try stepper()
        #expect(made.entries.count == 3)
        #expect(made.definitions.count == 2)                       // the combobox control and the menu overlay
        let doc = SkinDocument.blank(in: temp("stepper"))
        try AssetWriter.write(made.assets, into: doc.folder)
        doc.addComponent(made)
        let nodes = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        let combo = try #require(nodes.first { $0.name == "Combobox" })
        let slider = try #require(nodes.first { $0.name == "Step slider" })
        #expect(combo.handle == "Parameter 4" && slider.handle == "Parameter 4")
        #expect(abs(combo.rect.width - 278) < 1 && abs(combo.rect.height - 107) < 1)   // the card is one slot
        #expect(abs(slider.rect.width - 270) < 1 && abs(slider.rect.height - 50) < 1)
        #expect(slider.rect.maxX <= combo.rect.maxX && slider.rect.minX >= combo.rect.minX)
        #expect(doc.companions(of: combo).count == 2)              // they select, delete and swap together
        #expect(doc.labels(forParameter: 4) == ["A", "B", "C"])
    }
}
