import Foundation
import Testing
@testable import MPC_UI_Studio

struct ComponentKindTests {

    private func entry(_ type: String, _ data: String = "{}") throws -> JSON {
        try JSONParser.parse(Data("{\"componentData\":{\"type\":\"\(type)\",\"data\":\(data)}}".utf8))
    }

    @Test func knobsSplitByPolarity() throws {
        #expect(ComponentStore.kind(of: [try entry("Knob")]) == "Knobs")
        #expect(ComponentStore.kind(of: [try entry("Knob", "{\"polarity\":\"BiPolar\"}")]) == "Bipolar knobs")
    }

    @Test func slidersSplitByDirection() throws {
        #expect(ComponentStore.kind(of: [try entry("Slider", "{\"direction\":\"Horizontal\"}")]) == "Horizontal sliders")
        #expect(ComponentStore.kind(of: [try entry("Slider", "{\"direction\":\"Vertical\"}")]) == "Vertical sliders")
        #expect(ComponentStore.kind(of: [try entry("Slider")]) == "Vertical sliders")
    }

    @Test func buttonsSplitIntoPlainTextAndRadio() throws {
        #expect(ComponentStore.kind(of: [try entry("Button")]) == "Buttons")
        #expect(ComponentStore.kind(of: [try entry("Button"), try entry("Label")]) == "Buttons with text")
        #expect(ComponentStore.kind(of: [try entry("Button"), try entry("Button"), try entry("Button")]) == "Radio buttons")
    }

    @Test func differentControlsTogetherAreAGroup() throws {
        #expect(ComponentStore.kind(of: [try entry("Knob"), try entry("Slider")]) == "Groups")
        #expect(ComponentStore.kind(of: [try entry("Label")]) == "Text")
    }

    @Test func aSharedComponentIsListedByTheControlInsideIt() throws {
        let definition = try JSONParser.parse(Data("""
        {"key":"my slot","value":{"componentsData":[
          {"componentData":{"type":"Knob","data":{}}},{"componentData":{"type":"Label","data":{}}}]}}
        """.utf8))
        let wrapper = try entry("my slot")
        #expect(ComponentStore.kind(of: [wrapper], definitions: [definition]) == "Knobs")
        // Without its definition the wrapper is unknown.
        #expect(ComponentStore.kind(of: [wrapper]) == "Other")
    }

    @Test func aStyleMadeNameDecidesTheKind() throws {
        let wrapper = try entry("whatever")
        #expect(ComponentStore.kind(of: [wrapper], name: "70s Sunburst - Menu Knob") == "Menu knobs")
        #expect(ComponentStore.kind(of: [wrapper], name: "70s Sunburst - Bipolar Knob") == "Bipolar knobs")
        #expect(ComponentStore.kind(of: [wrapper], name: "70s Sunburst - Toggle") == "Toggles")
        #expect(ComponentStore.kind(of: [wrapper], name: "70s Sunburst - 3-way Buttons") == "Radio buttons")
        #expect(ComponentStore.kind(of: [wrapper], name: "amp env - Fader") == "Faders")
    }
}
