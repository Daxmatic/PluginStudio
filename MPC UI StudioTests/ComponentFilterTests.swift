//
//  ComponentFilterTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

struct ComponentFilterTests {

    private func component(_ name: String, kind: String) -> SavedComponent {
        SavedComponent(id: name, name: name, source: "", size: CGSize(width: 100, height: 100),
                       folder: URL(fileURLWithPath: "/tmp"), kind: kind)
    }

    private var groups: [(kind: String, items: [SavedComponent])] {
        [("Knobs", [component("Aurora - Knob", kind: "Knobs"), component("SDK Cyan - Knob", kind: "Knobs"),
                    component("Aurora - Bipolar Knob", kind: "Knobs")]),
         ("Faders", [component("Aurora - Fader", kind: "Faders")]),
         ("Toggles", [component("Lamp", kind: "Toggles")])]
    }

    @Test func nothingChosenShowsNothingSoTheListStartsFolded() {
        let filter = ComponentFilter()
        #expect(!filter.isActive)
        #expect(filter.sections(in: groups).isEmpty)
        #expect(filter.kinds(in: groups).map(\.name) == ["Knobs", "Faders", "Toggles"])
        #expect(filter.styles(in: groups).map(\.name) == ["Aurora", "Other", "SDK Cyan"])
    }

    @Test func aKindShowsItsComponentsAtOnceUnderTheirStyles() {
        var filter = ComponentFilter()
        filter.kind = "Knobs"
        let sections = filter.sections(in: groups)
        #expect(sections.map(\.heading) == ["Aurora", "SDK Cyan"])
        #expect(sections[0].items.map(\.name) == ["Aurora - Knob", "Aurora - Bipolar Knob"])
        // The style chips count only knobs now.
        #expect(filter.styles(in: groups).map(\.count) == [2, 1])
    }

    @Test func aStyleShowsAllItsKindsAndBothTogetherNarrowDown() {
        var filter = ComponentFilter()
        filter.style = "Aurora"
        #expect(filter.sections(in: groups).map(\.heading) == ["Knobs", "Faders"])
        #expect(filter.kinds(in: groups).map(\.name) == ["Knobs", "Faders"])
        filter.kind = "Faders"
        #expect(filter.sections(in: groups).flatMap(\.items).map(\.name) == ["Aurora - Fader"])
    }

    @Test func searchingWorksAcrossEverything() {
        var filter = ComponentFilter()
        filter.query = "  bipolar "
        #expect(filter.isActive)
        #expect(filter.sections(in: groups).flatMap(\.items).map(\.name) == ["Aurora - Bipolar Knob"])
    }

    @Test func aChosenChipStaysListedEvenWhenTheOtherChoiceLeavesItEmpty() {
        var filter = ComponentFilter()
        filter.kind = "Toggles"
        filter.style = "Aurora"
        #expect(filter.kinds(in: groups).contains { $0.name == "Toggles" && $0.count == 0 })
        #expect(filter.styles(in: groups).contains { $0.name == "Aurora" && $0.count == 0 })
        #expect(filter.sections(in: groups).isEmpty)
    }
}
