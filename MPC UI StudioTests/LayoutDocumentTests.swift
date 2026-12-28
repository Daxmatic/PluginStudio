//
//  LayoutDocumentTests.swift
//  MPC UI StudioTests
//
//  ui.json editing: shorthand and object controls, swaps, unknown-key
//  preservation, params.json loading and the radio-label advisor.
//

import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct LayoutDocumentTests {

    private static let sample = """
    {
        "pages": [
            {
                "name": "OSC",
                "controls": [
                    {"param": "Wave", "widget": "switch"},
                    "Cutoff",
                    {"param": "Level", "widget": "fader"},
                    "empty",
                    {"param": "Mode", "widget": "switch"}
                ]
            }
        ],
        "style": {"background": "ff101010"},
        "mpe": false,
        "kit": "amber",
        "knobFrames": 64
    }
    """

    private func table() -> ParameterTable {
        var t = ParameterTable()
        t.parameters = [
            PluginParameter(index: 0, name: "Wave", kind: .choice, choices: ["Sine", "Saw", "Square", "Pulse"]),
            PluginParameter(index: 1, name: "Cutoff", kind: .float, unit: "Hz"),
            PluginParameter(index: 2, name: "Level", kind: .float, unit: "%"),
            PluginParameter(index: 3, name: "Mode", kind: .choice, choices: ["Low Pass", "High Pass", "Band Pass"])
        ]
        return t
    }

    private func document() throws -> LayoutDocument {
        LayoutDocument(url: URL(fileURLWithPath: "/tmp/ui.json"), root: try JSONParser.parse(Self.sample), params: table())
    }

    @Test func parsesShorthandAndObjectControls() throws {
        let doc = try document()
        let page = try #require(doc.page)
        #expect(page.controls.count == 16)
        #expect(page.controls[0].widget == .switch && page.controls[0].param == "Wave")
        #expect(page.controls[1].widget == .slider && page.controls[1].param == "Cutoff")   // plain string = generic slider
        #expect(page.controls[2].widget == .fader)
        #expect(page.controls[3].widget == .empty)
        #expect(page.controls[15].widget == .empty)
    }

    @Test func editingKeepsUnknownKeys() throws {
        let doc = try document()
        doc.setControl(LayoutControl(widget: .knob, param: "Cutoff"), page: 0, slot: 1)
        #expect(doc.root["mpe"]?.boolValue == false)
        #expect(doc.root["kit"]?.stringValue == "amber")
        #expect(doc.root["knobFrames"]?.intValue == 64)
        #expect(doc.page?.controls[1].widget == .knob)
        #expect(doc.isDirty)
    }

    @Test func swapAndUndo() throws {
        let doc = try document()
        doc.swapSlots(page: 0, 0, 2)
        #expect(doc.page?.controls[0].widget == .fader)
        #expect(doc.page?.controls[2].widget == .switch)
        doc.undo()
        #expect(doc.page?.controls[0].widget == .switch)
    }

    @Test func trailingEmptySlotsAreTrimmedOnWrite() throws {
        let doc = try document()
        doc.setControl(.empty, page: 0, slot: 4)
        let controls = try #require(doc.root["pages"]?[0]?["controls"]?.arrayValue)
        #expect(controls.count == 3)   // slot 3 is an interior "empty", slot 4 was cleared and trimmed
    }

    @Test func choiceSwitchesAreCheckedAgainstTheRadioRule() throws {
        let doc = try document()
        // Wave: Sine/Saw/Square/Pulse → fits 3-char forms but the plugin labels are longer.
        let wave = try #require(doc.radioProblem(for: doc.page!.controls[0], page: 0, slot: 0))
        #expect(wave.suggestedLabels == ["Sin", "Saw", "Sqr", "Pul"])
        // Mode: Low Pass / High Pass / Band Pass → initials LP / HP / BP.
        let mode = try #require(doc.radioProblem(for: doc.page!.controls[4], page: 0, slot: 4))
        #expect(mode.suggestedLabels == ["LP", "HP", "BP"])
        #expect(doc.radioProblems().count == 2)
    }

    @Test func convertingToKnobWithMenuFixesTheProblem() throws {
        let doc = try document()
        doc.convertToKnobWithMenu(page: 0, slot: 0)
        let control = try #require(doc.page?.controls[0])
        #expect(control.widget == .knob)
        #expect(control.overlay == "menu")
        #expect(control.param == "Wave")          // binding untouched
        #expect(doc.radioProblems().count == 1)
        // And it is written as the SDK expects.
        let json = try #require(doc.root["pages"]?[0]?["controls"]?[0])
        #expect(json["widget"]?.stringValue == "knob")
        #expect(json["overlay"]?.stringValue == "menu")
    }

    @Test func pagesCanBeAddedMovedAndRemoved() throws {
        let doc = try document()
        doc.addPage(named: "FILTERXXXXXX")
        #expect(doc.pages.count == 2)
        #expect(doc.pages[1].name == "FILTERXX")      // tab names are capped at 8 characters
        doc.movePage(1, by: -1)
        #expect(doc.pages[0].name == "FILTERXX")
        doc.removePage(0)
        #expect(doc.pages.count == 1)
        doc.removePage(0)                              // the last page cannot be removed
        #expect(doc.pages.count == 1)
    }

    @Test func parametersLoadFromParamsFullJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-params-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appending(path: "build"), withIntermediateDirectories: true)
        let json = """
        [
            {"index": 0, "id": "gain", "name": "Gain", "kind": "float", "unit": "dB", "min": -24, "max": 12, "default": 0, "defaultNormalised": 0.667},
            {"index": 1, "id": "wave", "name": "Wave", "kind": "choice", "choices": ["Sine", "Saw"]}
        ]
        """
        try json.write(to: dir.appending(path: "build/params.full.json"), atomically: true, encoding: .utf8)
        let loaded = ParameterTable.discover(near: dir)
        #expect(loaded.parameters.count == 2)
        #expect(loaded.parameter(named: "gain")?.unit == "dB")           // case-insensitive fallback
        #expect(loaded.parameter(at: 1)?.isChoice == true)
        #expect(loaded.parameter(at: 0)?.defaultNormalised == 0.667)
    }
}
