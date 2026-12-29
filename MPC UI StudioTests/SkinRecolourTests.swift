import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct SkinRecolourTests {

    private func skinWithLabelsAndBar() throws -> SkinDocument {
        let doc = SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-recolour-\(UUID().uuidString)"))
        for id in ["label-name", "label-value", "bar-slider"] {
            let item = try #require(ComponentLibrary.items.first { $0.id == id })
            var options = LibraryOptions()
            options.parameter = 0
            // Built in the dark theme, so recolouring to the light theme has work to do.
            doc.addComponent(try #require(item.make(.glowOnNight, options)))
        }
        return doc
    }

    @Test func rolesMapOntoTheTheme() throws {
        let doc = try skinWithLabelsAndBar()
        let light = Theme.inkOnPaper
        #expect(doc.recolour(to: light) > 0)

        let nodes = try #require(doc.currentTab?.nodes)
        func textColour(_ title: String) -> String? {
            nodes.first { $0.name == title }?.data["textStyle"]?["colour"]?.stringValue
        }
        #expect(textColour("Parameter Name") == light.textMuted.argbString)
        #expect(textColour("Value Readout") == light.text.argbString)

        let bar = try #require(nodes.first { $0.type == "Slider" })
        #expect(bar.data["valueColour"]?.stringValue == light.accent.argbString)
        #expect(bar.data["backgroundColour"]?.stringValue == light.track.argbString)
    }

    @Test func recolouringKeepsTheStructureAndUndoes() throws {
        let doc = try skinWithLabelsAndBar()
        let before = doc.tui
        let shape = JSONWriter.string(before).components(separatedBy: "\"").filter { $0.hasSuffix("olour") }.count
        doc.recolour(to: .inkOnPaper)
        #expect(doc.tui != before)
        #expect(JSONWriter.string(doc.tui).components(separatedBy: "\"").filter { $0.hasSuffix("olour") }.count == shape)
        doc.undo()
        #expect(doc.tui == before)
    }

    @Test func recolouredTextMeetsContrastOnThePage() throws {
        let doc = try skinWithLabelsAndBar()
        for theme in Theme.all {
            doc.recolour(to: theme)
            for node in doc.currentTab?.nodes ?? [] where node.type == "Label" {
                let colour = try #require(RGBA.fromARGB(node.data["textStyle"]?["colour"]?.stringValue))
                #expect(RGBA.contrast(colour, theme.page) >= ContrastGrade.required, "\(node.name) on \(theme.name)")
            }
        }
    }

    @Test func transparentColoursAndNeutralDecorAreLeftAlone() {
        let json = JSON.object(JSONObject(pairs: [
            ("backgroundData", .object(JSONObject(pairs: [("colour", .string("0"))]))),
            ("shadowColour", .string("40000000")),
            ("lineColour", .string("ffe81f40"))
        ]))
        let result = SkinRecolour.recoloured(json, to: .inkOnPaper)
        #expect(result.json["backgroundData"]?["colour"]?.stringValue == "0")
        #expect(result.json["shadowColour"]?.stringValue == "40000000")
        #expect(result.json["lineColour"]?.stringValue != "ffe81f40")      // saturated → accent
        #expect(result.accents == 1)
    }

    nonisolated private static let fabricSkin = URL(fileURLWithPath: "/Users/dax/Development/projects/audio/mpc-plugins/AIR_Fabric_Select/Plugin Skins")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: SkinRecolourTests.fabricSkin.appending(path: "TUI.json").path),
                   "The AIR Fabric Select skin is not on this machine"))
    func fabricRecolourKeepsEveryWidgetAndDuplicateKeys() throws {
        let folder = Self.fabricSkin
        let tui = try JSONParser.parse(try Data(contentsOf: folder.appending(path: "TUI.json")))
        let result = SkinRecolour.recoloured(tui, to: .inkOnPaper)
        #expect(result.total > 0)
        #expect(SkinScene.tabs(from: result.json).map { $0.nodes.count } == SkinScene.tabs(from: tui).map { $0.nodes.count })
        let versions = { (json: JSON) in JSONWriter.string(json).components(separatedBy: "\"version\"").count }
        #expect(versions(result.json) == versions(tui))
    }
}
