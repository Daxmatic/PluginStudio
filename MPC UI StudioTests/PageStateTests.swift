//
//  PageStateTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct PageStateTests {

    private func skinWithMPECover() throws -> (SkinDocument, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-states-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        skin.params = ParameterTable(parameters: [
            PluginParameter(index: 0, name: "Cutoff", kind: .float),
            PluginParameter(index: 1, name: "MPE On", kind: .bool)
        ])
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        for x in [20.0, 320.0] {
            var options = LibraryOptions(); options.parameter = 0; options.origin = CGPoint(x: x, y: 20)
            let made = try #require(item.make(Theme.glowOnNight, options))
            try AssetWriter.write(made.assets, into: skin.folder)
            skin.addComponent(made)
        }
        return (skin, folder)
    }

    @Test func conditionsAreReadFromEveryKindOfHandle() {
        #expect(StateCondition.parse("IndexedEnabling/1/2/Parameter 7") == StateCondition(parameter: 7, count: 2, steps: [1]))
        #expect(StateCondition.parse("RangedEnabling/1/2/4/Parameter 3") == StateCondition(parameter: 3, count: 4, steps: [1, 2]))
        #expect(StateCondition.parse("NonZero/Parameter 5") == StateCondition(parameter: 5, count: 2, steps: [1]))
        #expect(StateCondition.parse("Parameter 5") == nil)
    }

    @Test func theCanvasShowsOnlyWhatTheViewedStateShows() throws {
        let (skin, folder) = try skinWithMPECover()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(skin.pageStates.isEmpty)
        let top = try #require(skin.currentTab?.nodes.filter { $0.depth == 0 })
        let first = top[0]
        skin.showOnly(first, whenParameter: 1, equals: 1, of: 2)

        let states = skin.pageStates
        #expect(states.map(\.name) == ["MPE On"])
        #expect(states.first?.labels == ["Off", "On"])
        // MPE On starts off, so the item for "on" is left out, the other one shows.
        let firstNow = try #require(skin.node(id: first.id))
        #expect(skin.isHiddenByState(firstNow))
        #expect(!skin.isHiddenByHand(firstNow))
        let second = try #require(skin.currentTab?.nodes.first { $0.depth == 0 && $0.id != first.id })
        #expect(!skin.isHidden(second))
        #expect(skin.stateLabel(of: firstNow) == "On only")

        skin.viewedStates[1] = 1
        #expect(!skin.isHidden(firstNow))
    }

    @Test func newItemsCanGoInTheViewedStateOnly() throws {
        let (skin, folder) = try skinWithMPECover()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try #require(skin.currentTab?.nodes.first { $0.depth == 0 })
        skin.showOnly(first, whenParameter: 1, equals: 1, of: 2)
        skin.viewedStates[1] = 1
        skin.newItemsInViewedStateOnly = true

        var options = LibraryOptions(); options.parameter = 0; options.origin = CGPoint(x: 20, y: 300)
        let made = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" }?.make(Theme.glowOnNight, options))
        skin.addComponent(made)
        let added = try #require(skin.currentTab?.nodes.last { $0.depth == 0 })
        #expect(StateCondition.conditions(of: skin.entry(at: added.path) ?? .null)
                == [StateCondition(parameter: 1, count: 2, steps: [1])])
        skin.viewedStates[1] = 0
        #expect(skin.isHidden(try #require(skin.node(id: added.id))))
    }
}
