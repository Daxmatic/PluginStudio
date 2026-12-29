import Testing
import Foundation
@testable import MPC_UI_Studio

struct MenuOverlayHandlesTests {
    nonisolated private static let arp = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/arp2600/skins/TUI.json")
    nonisolated private static let haveArp = FileManager.default.fileExists(atPath: arp.path)

    @Test func newMenuControlsOpenTheirListWithAnEmptyHandle() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "combobox-slider" })
        var o = LibraryOptions(); o.parameter = 2; o.fullNames = ["A", "B"]
        let made = try #require(item.make(Theme.all[0], o))
        let actions = made.definitions.flatMap { $0["value"]?["actions"]?.arrayValue ?? [] }
        let show = actions.filter { $0["handler"]?.stringValue == "Show Overlay" }
        #expect(!show.isEmpty)
        #expect(show.allSatisfy { $0["handleName"]?.stringValue == "" })
        // The Q-Link action keeps its handle.
        #expect(actions.contains { $0["handler"]?.stringValue == "Q-Link" && $0["handleName"]?.stringValue == "Data" })
    }

    @Test(.enabled(if: MenuOverlayHandlesTests.haveArp))
    func theSDKMenusOfARealSkinAreFixedAndKnobOverlaysAreLeftAlone() throws {
        let tree = try JSONParser.parse(Data(contentsOf: Self.arp))
        let result = MenuOverlayHandles.fixed(tree)
        let again = MenuOverlayHandles.fixed(result.tree)
        #expect(again.changed == 0)
        let text = JSONWriter.string(result.tree)
        // Every menu action (MPE boxes, the LFO Shape knob) now has an empty handle.
        let menuActions = text.components(separatedBy: "\"handler\": \"Show Overlay\"").dropFirst()
            .filter { $0.prefix(200).contains("menu overlay") }
        #expect(!menuActions.isEmpty)
        #expect(menuActions.allSatisfy { $0.prefix(200).contains("\"handleName\": \"\"") })
        // Knob overlays keep "Data", and the overlay widgets keep their two "version" keys.
        #expect(text.contains("\"handleName\": \"Data\",\n") || text.contains("\"handleName\": \"Data\""))
        #expect(text.components(separatedBy: "\"type\": \"MenuOverlay\",\n").count
                == JSONWriter.string(tree).components(separatedBy: "\"type\": \"MenuOverlay\",\n").count)
    }
}
