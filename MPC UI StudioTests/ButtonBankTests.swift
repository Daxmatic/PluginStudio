//
//  ButtonBankTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct ButtonBankTests {

    private func bank(_ options: LibraryOptions) throws -> GeneratedComponent {
        let item = try #require(ComponentLibrary.items.first { $0.id == "button-bank-2x2" })
        #expect(item.parameterCount == 4)
        return try #require(item.make(Theme.glowOnNight, options))
    }

    private func bound(_ entry: JSON) -> String? {
        entry["handle remapping"]?["map"]?.arrayValue?.first?["value"]?.stringValue
    }

    @Test func fourButtonsEachWithTheirOwnParameterAndNameUnderneath() throws {
        var options = LibraryOptions()
        options.origin = CGPoint(x: 23, y: 45)
        options.parameter = 15
        options.moreParameters = [45, 82, 88]
        let made = try bank(options)
        #expect(made.bounds == CGRect(origin: CGPoint(x: 23, y: 45), size: SlotGrid.slotSize))
        let types = made.entries.compactMap { $0["componentData"]?["type"]?.stringValue }
        // The card, then per button its name first (underneath) and the button over it.
        #expect(types == ["Image"] + Array(repeating: ["Label", "Button"], count: 4).flatMap { $0 })
        let buttons = made.entries.filter { $0["componentData"]?["type"]?.stringValue == "Button" }
        #expect(buttons.map(bound) == ["Parameter 15", "Parameter 45", "Parameter 82", "Parameter 88"])
        let names = made.entries.filter { $0["componentData"]?["type"]?.stringValue == "Label" }
        #expect(names.map(bound) == ["Parameter 15", "Parameter 45", "Parameter 82", "Parameter 88"])
        #expect(names.allSatisfy { $0["componentData"]?["data"]?["type"]?.stringValue == "Name" })
    }

    @Test func partsStayInsideTheCardEdgeAndButtonsDoNotOverlap() throws {
        var options = LibraryOptions()
        options.parameter = 0
        let made = try bank(options)
        let inner = made.bounds.insetBy(dx: CardLayout.edge, dy: CardLayout.edge)
        let rects = try made.entries.dropFirst().map { try #require(ComponentCapture.boundsRect(of: $0)) }
        #expect(rects.allSatisfy { inner.insetBy(dx: -0.01, dy: -0.01).contains($0) })
        let buttons = zip(made.entries.dropFirst(), rects)
            .filter { $0.0["componentData"]?["type"]?.stringValue == "Button" }.map(\.1)
        for (i, a) in buttons.enumerated() {
            for b in buttons.dropFirst(i + 1) { #expect(!a.intersects(b)) }
        }
        // Each name lies within its own button, so a tap on the name is a tap on the button above it.
        let labels = zip(made.entries.dropFirst(), rects)
            .filter { $0.0["componentData"]?["type"]?.stringValue == "Label" }.map(\.1)
        for (label, button) in zip(labels, buttons) { #expect(button.contains(label)) }
    }

    @Test func missingParametersFollowTheFirst() {
        var options = LibraryOptions()
        options.parameter = 10
        options.moreParameters = [30]
        #expect((0..<4).map { options.parameter(forPart: $0) } == [10, 30, 12, 13])
    }

    @Test func aNewBankTakesFreeOnOffParametersFirst() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-bank-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let skin = SkinDocument.blank(in: folder)
        skin.params = ParameterTable(parameters: [
            PluginParameter(index: 0, name: "Cutoff", kind: .float),
            PluginParameter(index: 1, name: "Hard Sync", kind: .bool),
            PluginParameter(index: 2, name: "Reso", kind: .float),
            PluginParameter(index: 3, name: "LFO Mode", kind: .choice, choices: ["Free", "Sync"]),
            PluginParameter(index: 4, name: "Wave", kind: .choice, choices: ["Sin", "Saw", "Sqr"]),
            PluginParameter(index: 5, name: "MPE On", kind: .bool)
        ])
        let item = try #require(ComponentLibrary.items.first { $0.id == "button-bank-2x2" })
        var options = LibraryOptions()
        options.bindFreeParameters(for: item, in: skin)
        #expect(options.parameter == 1)
        #expect(options.moreParameters == [3, 5, 0])
    }

    // MARK: Radio bank

    private func radio(_ options: LibraryOptions) throws -> GeneratedComponent {
        let item = try #require(ComponentLibrary.items.first { $0.id == ComponentLibrary.radioBankID })
        return try #require(item.make(Theme.glowOnNight, options))
    }

    @Test func aRadioBankIsOneGroupOnOneParameterWithTheChoiceNames() throws {
        var options = LibraryOptions()
        options.parameter = 5
        options.fullNames = ["Sine", "Tri", "Saw", "Pulse"]
        let made = try radio(options)
        let buttons = made.entries.filter { $0["componentData"]?["type"]?.stringValue == "Button" }
        #expect(buttons.map(bound) == Array(repeating: "Parameter 5", count: 4))
        #expect(buttons.compactMap { $0["componentData"]?["data"]?["buttonId"]?.intValue } == [0, 1, 2, 3])
        #expect(buttons.allSatisfy { $0["componentData"]?["data"]?["numButtonsInGroup"]?.intValue == 4 })
        let texts = made.entries.filter { $0["componentData"]?["type"]?.stringValue == "Label" }
        #expect(texts.compactMap { $0["componentData"]?["data"]?["text"]?.stringValue } == ["Sine", "Tri", "Saw", "Pulse"])
        #expect(texts.allSatisfy { $0["componentData"]?["data"]?["type"]?.stringValue == "Text" && bound($0) == "Parameter 5" })
        // Each name comes before its button, so the button is on top and takes the tap.
        let types = made.entries.compactMap { $0["componentData"]?["type"]?.stringValue }
        #expect(types == ["Image"] + Array(repeating: ["Label", "Button"], count: 4).flatMap { $0 })
        #expect(made.replacementStrings.first?["value"]?.arrayValue?.compactMap(\.stringValue) == ["Sine", "Tri", "Saw", "Pulse"])
    }

    @Test func aChoiceOfThreeGetsThreeButtonsInAGroupOfThree() throws {
        var options = LibraryOptions()
        options.parameter = 2
        options.fullNames = ["LP", "BP", "HP"]
        let made = try radio(options)
        let buttons = made.entries.filter { $0["componentData"]?["type"]?.stringValue == "Button" }
        #expect(buttons.count == 3)
        #expect(buttons.allSatisfy { $0["componentData"]?["data"]?["numButtonsInGroup"]?.intValue == 3 })
    }

    @Test func aNewRadioBankTakesAFreeChoiceOfFourFirst() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-radiobank-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let skin = SkinDocument.blank(in: folder)
        skin.params = ParameterTable(parameters: [
            PluginParameter(index: 0, name: "Mode", kind: .choice, choices: ["Free", "Sync"]),
            PluginParameter(index: 1, name: "Filter", kind: .choice, choices: ["LP", "BP", "HP"]),
            PluginParameter(index: 2, name: "LFO Wave", kind: .choice, choices: ["Sine", "Tri", "Saw", "Sqr", "S&H"]),
            PluginParameter(index: 3, name: "Wave", kind: .choice, choices: ["Sine", "Tri", "Saw", "Pulse"])
        ])
        let item = try #require(ComponentLibrary.items.first { $0.id == ComponentLibrary.radioBankID })
        var options = LibraryOptions()
        options.bindFreeParameters(for: item, in: skin)
        #expect(options.parameter == 3)
    }
}
