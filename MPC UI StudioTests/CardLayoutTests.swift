//
//  CardLayoutTests.swift
//  MPC UI StudioTests
//
//  Cards are laid out by the SDK's card rules when they change size: nothing within 4 px of the edge,
//  knobs and film-strip faders placed at their own size, no new overlaps, and what can't fit reported.
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@Suite("Card layout")
struct CardLayoutTests {

    private typealias Part = CardLayout.Part

    private func part(_ name: String, _ type: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Part {
        Part(name: name, type: type, rect: CGRect(x: x, y: y, width: w, height: h))
    }

    /// The SDK's film-strip knob card (gen_ui.py knob_component, 90 px knob).
    private var sdkKnobCard: [Part] {
        [part("focus", "Focus", 0, 0, 278, 107), part("knob", "Knob", 8, 8, 90, 90),
         part("name", "Label", 110, 12, 156, 36), part("value", "Label", 110, 52, 156, 42)]
    }

    /// The SDK's fader card (gen_ui.py fader_component).
    private var sdkFaderCard: [Part] {
        [part("focus", "Focus", 0, 0, 278, 107), part("name", "Label", 15, 6, 135, 34),
         part("value", "Label", 150, 6, 113, 34), part("fader", "Knob", 15, 50, 248, 48)]
    }

    /// Every part except the card's surfaces is at least 4 px inside the card.
    private func allInside(_ result: CardLayout.Result, _ parts: [Part], _ size: CGSize) -> Bool {
        let inner = CGRect(origin: .zero, size: size).insetBy(dx: CardLayout.edge, dy: CardLayout.edge)
        let card = CGRect(x: 0, y: 0, width: 278, height: 107)
        return parts.indices.allSatisfy { i in
            CardLayout.isSurface(parts[i], in: card) || inner.contains(result.rects[i]!)
        }
    }

    @Test func theSDKsOwnCardsComeOutTheSameAtTheirOwnSize() {
        let size = CGSize(width: 278, height: 107)
        let knob = CardLayout.layout(sdkKnobCard, from: size, to: size)
        #expect(knob.kind == .knob)
        #expect(knob.rects == sdkKnobCard.map(\.rect))
        let fader = CardLayout.layout(sdkFaderCard, from: size, to: size)
        #expect(fader.kind == .fader)
        #expect(fader.rects == sdkFaderCard.map(\.rect))
        #expect(knob.problems.isEmpty && fader.problems.isEmpty)
    }

    @Test("A knob card keeps its knob, and its text fills the rest", arguments: [232.0, 272.0, 300.0])
    func knobCardResized(width: Double) throws {
        // A knob on the very edge, like the cards that stuck out before.
        let parts = [part("panel", "Image", 0, 0, 278, 107), part("knob", "Knob", 0, 8, 90, 90),
                     part("name", "Label", 100, 12, 170, 36), part("value", "Label", 100, 52, 170, 42)]
        let size = CGSize(width: width, height: 104)
        let result = CardLayout.layout(parts, from: CGSize(width: 278, height: 107), to: size)
        #expect(result.kind == .knob)
        #expect(result.problems.isEmpty)
        #expect(allInside(result, parts, size))
        let knob = try #require(result.rects[1])
        #expect(knob.size == CGSize(width: 90, height: 90))
        #expect(try #require(result.rects[2]).minX == knob.maxX + CardLayout.knobGap)
        #expect(try #require(result.rects[2]).maxX == size.width - CardLayout.textRight)
        #expect(result.rects[0] == CGRect(origin: .zero, size: size))     // the panel fills the card
    }

    @Test func aSliderStretchesAndAFilmStripFaderIsCentred() throws {
        let size = CGSize(width: 240, height: 107)
        let slider = sdkFaderCard.map { $0.name == "fader" ? Part(name: "fader", type: "Slider", rect: $0.rect) : $0 }
        let stretched = CardLayout.layout(slider, from: CGSize(width: 278, height: 107), to: size)
        #expect(try #require(stretched.rects[3]) == CGRect(x: 15, y: 50, width: 210, height: 48))
        #expect(allInside(stretched, slider, size))

        // A 248 px film strip can't shrink into a 240 px card: it is reported, not squeezed.
        let strip = CardLayout.layout(sdkFaderCard, from: CGSize(width: 278, height: 107), to: size)
        #expect(try #require(strip.rects[3]).width == 248)
        #expect(strip.problems.count == 1)
    }

    @Test func otherCardsAreScaledAndPulledInsideTheEdge() throws {
        let parts = [part("focus", "Focus", 0, 0, 278, 107), part("knob", "Knob", 0, 0, 60, 60),
                     part("a", "Button", 200, 60, 80, 50), part("b", "Button", 100, 60, 80, 50)]
        let size = CGSize(width: 200, height: 90)
        let result = CardLayout.layout(parts, from: CGSize(width: 278, height: 107), to: size)
        #expect(result.kind == .other)
        #expect(allInside(result, parts, size))
        #expect(try #require(result.rects[1]).size == CGSize(width: 60, height: 60))
    }

    @Test func partsThatWereApartAndNowOverlapAreReported() {
        // Two knobs side by side, squeezed into a card narrower than both.
        let parts = [part("left", "Knob", 10, 10, 90, 90), part("right", "Knob", 110, 10, 90, 90)]
        let result = CardLayout.layout(parts, from: CGSize(width: 210, height: 110), to: CGSize(width: 150, height: 110))
        #expect(result.problems.contains { $0.contains("overlap") })
    }

    @Test func aDefinitionResizedInTheFileIsLaidOutAndReportsProblems() throws {
        let json = """
        {"pageData": {"componentDefinitions": {"localComponentDefinitions": [{"key": "card", "value": {"componentsData": [
          {"bounds": {"bounds": "0 0 278 107"}, "componentData": {"type": "Focus", "name": "focus", "data": {}}},
          {"bounds": {"bounds": "-6 8 90 90"}, "componentData": {"type": "Knob", "name": "knob", "data": {}}},
          {"bounds": {"bounds": "100 12 170 36"}, "componentData": {"type": "Label", "name": "name", "data": {}}},
          {"bounds": {"bounds": "100 52 170 42"}, "componentData": {"type": "Label", "name": "value", "data": {}}}
        ]}}]}, "tabs": []}}
        """
        var root = try JSONParser.parse(Data(json.utf8))
        let result = try #require(TouchFit.resizeDefinition("card", in: &root, from: CGSize(width: 278, height: 107),
                                                             to: CGSize(width: 232, height: 104)) { _ in nil })
        #expect(result.problems.isEmpty)
        let path: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions"),
                              .index(0), .key("value"), .key("componentsData")]
        let bounds = try #require(root.value(at: path)?.arrayValue).map { $0["bounds"]?["bounds"]?.stringValue }
        #expect(bounds[0] == "0 0 232 104")
        #expect(bounds[1] == "7 7 90 90")       // centred top to bottom, 7 px in: never outside the card again
    }
}

@MainActor
struct CardLayoutCheckTests {

    @Test func aPartOutsideItsCardIsFlaggedAndLayingOutCardsClearsIt() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let model = AppModel()
        model.setPreviewSkin(skin, folder: skin.folder)
        let tab = try #require(skin.currentTab)
        // A part of the first card that can be moved, pushed 20 px out of the left of its card.
        let card = try #require(tab.nodes.first { $0.depth == 0 && $0.isContainer && !$0.isImported && skin.canMove($0) })
        let at = try #require(tab.nodes.firstIndex { $0.id == card.id })
        let part = try #require(tab.nodes[(at + 1)...].prefix { $0.depth > 0 }
            .first { !$0.isContainer && $0.type != "Focus" && skin.canMove($0) })
        skin.setRect(id: part.id, to: part.rect.offsetBy(dx: card.rect.minX - part.rect.minX - 20, dy: 0))

        func cardIssues() throws -> [LintIssue] {
            SkinLinter.lint(tab: try #require(skin.currentTab), folder: skin.folder).filter(\.isCardLayout)
        }
        #expect(try cardIssues().contains { $0.message.contains("outside its card") })

        #expect(model.layOutCardsOnPage() >= 1)
        #expect(try cardIssues().isEmpty)
    }
}
