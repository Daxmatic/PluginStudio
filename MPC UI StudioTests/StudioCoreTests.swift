//
//  StudioCoreTests.swift
//  MPC UI StudioTests
//
//  Scene derivation, the generated component library, the radio-label rule
//  and structure-preserving edits.
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

// MARK: - Radio label rule

struct RadioLabelRuleTests {

    @Test func classicWaveformsFitInThreeCharacters() {
        let verdict = RadioLabelRule.evaluate(choices: ["Sine", "Saw", "Square", "Pulse"])
        #expect(verdict.outcome == .fits(labels: ["Sin", "Saw", "Sqr", "Pul"]))
    }

    @Test func fiveOrMoreOptionsUseKnobWithMenu() {
        let verdict = RadioLabelRule.evaluate(choices: ["A", "B", "C", "D", "E"])
        #expect(!verdict.isCompliant)
    }

    @Test func nonUniqueShortFormsUseKnobWithMenu() {
        // "Sync A" / "Sync B" would both collapse to "SA"/"SB"; "Release"/"Reverb" both start "Re".
        let verdict = RadioLabelRule.evaluate(choices: ["Delay 1", "Delay 2"])
        #expect(!verdict.isCompliant)
    }

    @Test func everyAbbreviationIsAtMostThreeCharacters() {
        for word in ["Sine", "Triangle", "Saw", "Pulse", "Envelope", "Random", "Bright"] {
            let short = RadioLabelRule.abbreviate(word)
            #expect(short != nil)
            #expect((short?.count ?? 99) <= 3)
        }
    }
}

// MARK: - Library output

struct ComponentLibraryTests {

    @Test func knobStripHasTheRightGeometry() throws {
        let strip = try #require(AssetRenderer.knobStrip(theme: .glowOnNight, style: .arc, size: 64, frames: 10, bipolar: false))
        #expect(strip.width == 64)
        #expect(strip.height == 640)
        #expect(AssetRenderer.pngData(strip)?.isEmpty == false)
    }

    @Test(arguments: ComponentLibrary.items.map(\.id))
    func everyItemRendersParseableEntries(id: String) throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == id })
        for theme in Theme.all {
            var options = LibraryOptions()
            options.parameter = 3
            options.frames = 8
            let component = try #require(item.make(theme, options), "\(id) failed in \(theme.name)")
            #expect(!component.entries.isEmpty)
            // Every entry must survive the MPC-faithful writer/parser round trip.
            for entry in component.entries {
                let reparsed = try JSONParser.parse(JSONWriter.string(entry))
                #expect(reparsed == entry)
                #expect(reparsed["componentData"]?["type"]?.stringValue != nil)
                #expect(RectString.parse(reparsed["bounds"]?["bounds"]?.stringValue ?? "") != nil)
            }
            for (path, data) in component.assets {
                #expect(path.hasPrefix("studio/"))
                #expect(!data.isEmpty)
            }
        }
    }

    @Test func radioCaptionsAreTruncatedToThreeCharacters() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "radio-3" })
        var options = LibraryOptions()
        options.parameter = 1
        options.captions = ["Triangle", "Sawtooth", "Square"]
        let component = try #require(item.make(.inkOnPaper, options))
        // Three buttons, plus the name and value labels above and below them.
        #expect(component.entries.count == 5)
        let buttons = component.entries.filter { $0["componentData"]?["type"]?.stringValue == "Button" }
        #expect(buttons.count == 3)
        #expect(component.entries.filter { $0["componentData"]?["type"]?.stringValue == "Label" }.count == 2)
        // Buttons form a radio group of three, numbered 0...2, all on one parameter.
        for (i, entry) in buttons.enumerated() {
            let data = try #require(entry["componentData"]?["data"])
            #expect(data["buttonId"]?.intValue == i)
            #expect(data["numButtonsInGroup"]?.intValue == 3)
        }
        // The captions baked into the image names are the truncated forms.
        let names = component.assets.keys.joined(separator: " ")
        #expect(names.contains("tri") && names.contains("saw") && names.contains("squ"))
        #expect(!names.contains("triangle"))
    }

    @Test func radioGroupKeepsFullNamesOnTheDataWheel() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "radio-2" })
        var options = LibraryOptions()
        options.parameter = 5
        options.fullNames = ["Low Pass", "High Pass"]
        let component = try #require(item.make(.glowOnNight, options))
        let replacement = try #require(component.replacementStrings.first)
        #expect(replacement["key"]?.stringValue == "Parameter 5")
        #expect(replacement["value"]?.arrayValue?.compactMap(\.stringValue) == ["Low Pass", "High Pass"])
    }

    @Test func themesMeetTextContrast() {
        for theme in Theme.all + Theme.sdkKits {
            #expect(theme.textContrast >= 4.5, "\(theme.name) primary text")
            #expect(theme.mutedTextContrast >= 4.5, "\(theme.name) muted text")
        }
    }
}

// MARK: - Editing

@MainActor
struct SkinEditingTests {

    private func blank() -> SkinDocument {
        SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-test-\(UUID().uuidString)"))
    }

    @Test func insertingAKnobAddsOneNodeAndUndoRemovesIt() throws {
        let doc = blank()
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        var options = LibraryOptions()
        options.parameter = 0
        options.frames = 4
        let component = try #require(item.make(.glowOnNight, options))
        doc.addComponent(component)
        #expect(doc.currentTab?.nodes.count == 1)
        #expect(doc.currentTab?.nodes.first?.handle == "Parameter 0")
        doc.undo()
        #expect(doc.currentTab?.nodes.isEmpty == true)
        doc.redo()
        #expect(doc.currentTab?.nodes.count == 1)
    }

    @Test func movingAndResizingEditsOnlyTheBounds() throws {
        let doc = blank()
        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        var options = LibraryOptions()
        options.parameter = 2
        options.origin = CGPoint(x: 100, y: 100)
        doc.addComponent(try #require(item.make(.inkOnPaper, options)))
        let button = try #require(doc.currentTab?.nodes.first { $0.type == "Button" })
        let id = button.id
        let start = button.rect.origin   // below the name label

        doc.move(ids: [id], by: CGSize(width: 10, height: -20))
        #expect(doc.node(id: id)?.rect.origin == CGPoint(x: start.x + 10, y: start.y - 20))

        doc.setRect(id: id, to: CGRect(x: 50, y: 60, width: 200, height: 70))
        #expect(doc.node(id: id)?.rect == CGRect(x: 50, y: 60, width: 200, height: 70))
        #expect(doc.node(id: id)?.handle == "Parameter 2")
    }

    @Test func aDragIsOneUndoStep() throws {
        let doc = blank()
        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        var options = LibraryOptions()
        options.parameter = 0
        options.origin = CGPoint(x: 10, y: 10)
        doc.addComponent(try #require(item.make(.inkOnPaper, options)))
        let id = try #require(doc.currentTab?.nodes.first?.id)

        doc.beginGesture()
        for _ in 0..<20 { doc.move(ids: [id], by: CGSize(width: 1, height: 0)) }
        doc.endGesture()
        #expect(doc.node(id: id)?.rect.minX == 30)
        doc.undo()
        #expect(doc.node(id: id)?.rect.minX == 10)
    }

    @Test func deleteAndDuplicate() throws {
        let doc = blank()
        let item = try #require(ComponentLibrary.items.first { $0.id == "toggle-lamp" })
        var options = LibraryOptions()
        options.parameter = 0
        doc.addComponent(try #require(item.make(.inkOnPaper, options)))
        let id = try #require(doc.currentTab?.nodes.first { $0.type == "Button" }?.id)
        let before = try #require(doc.currentTab?.nodes.count)
        doc.duplicate(ids: [id])
        let duplicated = try #require(doc.currentTab?.nodes.count)
        #expect(duplicated > before)
        doc.delete(ids: doc.selection)
        #expect(doc.currentTab?.nodes.count == before)
    }

    @Test func blankSkinWritesAParseableTUI() throws {
        let doc = blank()
        let text = JSONWriter.string(doc.tui)
        let reparsed = try JSONParser.parse(text)
        #expect(reparsed == doc.tui)
        #expect(reparsed["pageData"]?["version"]?.intValue == 1)
        #expect(SkinScene.tabs(from: reparsed).count == 1)
    }
}

// MARK: - Real skin

struct FabricSceneTests {
    private static let skins = URL(fileURLWithPath:
        "/Users/dax/Development/projects/audio/mpc-plugins/AIR_Fabric_Select/Plugin Skins")
    private static var available: Bool {
        FileManager.default.fileExists(atPath: skins.appending(path: "TUI.json").path)
    }

    @Test(.enabled(if: FabricSceneTests.available))
    func fabricOpensWithTabsAndWidgets() throws {
        let data = try Data(contentsOf: Self.skins.appending(path: "TUI.json"))
        let tabs = SkinScene.tabs(from: try JSONParser.parse(data))
        #expect(!tabs.isEmpty)
        let nodes = tabs.flatMap(\.nodes)
        #expect(!nodes.isEmpty)
        let types = Set(nodes.map(\.type))
        #expect(types.contains("Knob") || types.contains("Button") || types.contains("Image"))
        // Node ids are unique within a tab.
        for tab in tabs { #expect(Set(tab.nodes.map(\.id)).count == tab.nodes.count) }
    }

    @MainActor
    @Test(.enabled(if: FabricSceneTests.available))
    func editingKeepsDuplicateVersionKeys() throws {
        let doc = try SkinDocument.open(Self.skins, isEditable: true)
        let before = JSONWriter.string(doc.tui).components(separatedBy: "\"version\"").count
        if let node = doc.currentTab?.nodes.first(where: { doc.canMove($0) }) {
            doc.move(ids: [node.id], by: CGSize(width: 5, height: 5))
        }
        let after = JSONWriter.string(doc.tui).components(separatedBy: "\"version\"").count
        #expect(before == after)
    }
}
