//
//  ScreenComponentsTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Testing
@testable import MPC_UI_Studio

struct ScreenComponentsTests {

    private func make(_ id: String, parameter: Int? = 20) throws -> GeneratedComponent {
        let item = try #require(ComponentLibrary.items.first { $0.id == id })
        var options = LibraryOptions()
        options.parameter = parameter
        return try #require(item.make(Theme.glowOnNight, options))
    }

    private func handles(_ entry: JSON) -> [String] {
        entry["bounds"]?["additionalInvalidatingHandles"]?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    @Test func lcdReadoutShowsNameAndValueOverAnInvisibleSlider() throws {
        let made = try make("lcd-readout")
        let types = made.entries.compactMap { $0["componentData"]?["type"]?.stringValue }
        #expect(types == ["Image", "Label", "Label", "Knob"])
        let slider = try #require(made.entries.last)
        #expect(slider["componentData"]?["data"]?["knobType"]?.stringValue == "ValueSlider")
        #expect(slider["componentData"]?["data"]?["textStyle"]?["colour"]?.stringValue == "00000000")
        // Everything that reads the value is bound to the same parameter.
        let bound = made.entries.dropFirst().compactMap { $0["handle remapping"]?["map"]?.arrayValue?.first?["value"]?.stringValue }
        #expect(bound == ["Parameter 20", "Parameter 20", "Parameter 20"])
    }

    @Test func pagedGridBindsTilesThenPageButtonsThenPageText() throws {
        let made = try make("paged-grid")
        func parameter(_ name: String) -> String? {
            made.entries.first { $0["componentData"]?["name"]?.stringValue == name }?["handle remapping"]?["map"]?.arrayValue?.first?["value"]?.stringValue
        }
        #expect(parameter("Tile 1") == "Parameter 20")
        #expect(parameter("Tile 8") == "Parameter 27")
        #expect(parameter("Page back") == "Parameter 28")
        #expect(parameter("Page next") == "Parameter 29")
        #expect(parameter("Page text") == "Parameter 30")
        #expect(ComponentLibrary.gridParameterCount == 11)
        // 8 tiles with their text, two page buttons and the page text.
        #expect(made.entries.count == 8 * 2 + 3)
        // Nothing lies outside the bounds the component reports.
        for entry in made.entries {
            let rect = try #require(ComponentCapture.boundsRect(of: entry))
            #expect(made.bounds.insetBy(dx: -0.5, dy: -0.5).contains(rect))
        }
    }

    @Test func switchableBackgroundsShowOneAtATime() throws {
        let made = try make("page-layers")
        #expect(made.entries.count == ComponentLibrary.backgroundLayers)
        let all = made.entries.flatMap(handles)
        #expect(all == ["IndexedEnabling/0/3/Parameter 20", "IndexedEnabling/1/3/Parameter 20", "IndexedEnabling/2/3/Parameter 20"])
        #expect(made.entries.allSatisfy { $0["bounds"]?["version"]?.intValue == 2 })
        #expect(made.assets.count == 3)
    }

    @Test func withoutAParameterEveryLayerStaysVisible() throws {
        let made = try make("page-layers", parameter: nil)
        #expect(made.entries.flatMap(handles).isEmpty)
    }
}
