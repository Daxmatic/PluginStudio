//
//  HiddenLayersTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct HiddenLayersTests {

    private func skinWithTwoWidgets() throws -> SkinDocument {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-hide-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        for (i, x) in [100.0, 400.0].enumerated() {
            var options = LibraryOptions()
            options.parameter = i
            options.origin = CGPoint(x: x, y: 100)
            let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
            let made = try #require(item.make(.inkOnPaper, options))
            try AssetWriter.write(made.assets, into: folder)
            skin.addComponent(made)
        }
        return skin
    }

    @Test func hidingALayerSkipsItWhenClickingAndLeavesTheFileAlone() throws {
        let skin = try skinWithTwoWidgets()
        let knobs = try #require(skin.currentTab?.nodes.filter { $0.type == "Knob" })
        #expect(knobs.count == 2)
        let target = knobs[0]
        let point = CGPoint(x: target.rect.midX, y: target.rect.midY)
        #expect(skin.hitTest(point)?.id == target.id)

        let revision = skin.revision
        skin.toggleHidden(ids: [target.id])
        #expect(skin.isHidden(target))
        #expect(!skin.isHidden(knobs[1]))
        #expect(skin.hitTest(point)?.id != target.id)
        // Hiding is not an edit: nothing to save, nothing to undo.
        #expect(skin.revision == revision)
        #expect(!skin.isDirty || skin.revision == revision)

        skin.toggleHidden(ids: [target.id])
        #expect(!skin.isHidden(target))
        #expect(skin.hitTest(point)?.id == target.id)
    }

    @Test func showAllBringsEveryLayerBack() throws {
        let skin = try skinWithTwoWidgets()
        let ids = Set(try #require(skin.currentTab?.nodes.map(\.id)))
        skin.toggleHidden(ids: ids)
        #expect(skin.hiddenIDs == ids)
        skin.showAllLayers()
        #expect(skin.hiddenIDs.isEmpty)
    }

    @Test func partsOfAHiddenComponentAreHiddenToo() throws {
        let skin = try skinWithTwoWidgets()
        let node = try #require(skin.currentTab?.nodes.first)
        skin.toggleHidden(ids: [node.id])
        let child = SceneNode(id: node.id + "/0", path: node.path, name: "part", type: "Knob", rect: node.rect, depth: 1,
                              sharedDefinition: "x", isContainer: false, handle: nil, boundsKind: node.boundsKind, data: node.data,
                              whenVisible: "Always", isImported: false)
        #expect(skin.isHidden(child))
    }
}
