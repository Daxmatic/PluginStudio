import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct GroupOutlineTests {

    private func entry(_ name: String, _ bounds: String, focus: String = "Yes", type: String = "Knob") throws -> JSON {
        try JSONParser.parse(Data("""
        {"version": 2, "componentData": {"version": 1, "name": "\(name)", "type": "\(type)", "data": {"version": 1}},
         "handle remapping": {"version": 1, "map": []},
         "bounds": {"version": 1, "acceptsHWFocus": "\(focus)", "showWhenDataModelInvalid": "Hide", "whenVisible": "Always",
                    "boundsType": "Absolute", "bounds": "\(bounds)"}}
        """.utf8))
    }

    private let rows = [CGRect(x: 13, y: 35, width: 1250, height: 127), CGRect(x: 13, y: 186, width: 1250, height: 127)]

    private func outlines(_ list: [JSON]) -> [JSON] { list.filter(GroupOutline.isOutline) }
    private func rect(_ e: JSON) -> CGRect? { RectString.parse(e["bounds"]?["bounds"]?.stringValue ?? "") }

    @Test func eachCardGetsItsFramesColourBehindTheCards() throws {
        let list = [try entry("page", "0 0 1280 628", focus: "No", type: "Image"),
                    try entry("a", "23 45 278 107"), try entry("b", "343 45 278 107"), try entry("c", "23 196 278 107")]
        let result = GroupOutline.rewritten(list, frames: rows, settings: GroupOutline.Settings())
        let made = outlines(result)
        #expect(made.count == 3)
        #expect(made.map { $0["componentData"]?["data"]?["outlineColour"]?.stringValue } == ["ffe53935", "ffe53935", "fffb8c00"])
        // After the picture, before the first card.
        #expect(result[0]["componentData"]?["name"]?.stringValue == "page")
        #expect(GroupOutline.isOutline(result[1]) && !GroupOutline.isOutline(result[4]))
        #expect(made.allSatisfy { $0["bounds"]?["acceptsHWFocus"]?.stringValue == "No" })
    }

    @Test func anOutlineStaysInsideItsFrameAndAroundItsCard() throws {
        // A card that fills its frame's whole height: the outline cannot grow past the frame.
        let list = [try entry("tall", "23 36 278 125")]
        let made = outlines(GroupOutline.rewritten(list, frames: rows, settings: GroupOutline.Settings()))
        let first = try #require(made.first)
        let box = try #require(rect(first))
        #expect(rows[0].contains(box))
        #expect(box.contains(CGRect(x: 23, y: 36, width: 278, height: 125)))
    }

    @Test func aCardOutsideEveryFrameGetsNothingAndRewritingReplacesOldOutlines() throws {
        let list = [try entry("loose", "23 400 278 107"), try entry("a", "23 45 278 107")]
        let once = GroupOutline.rewritten(list, frames: rows, settings: GroupOutline.Settings())
        #expect(outlines(once).count == 1)
        #expect(GroupOutline.rewritten(once, frames: rows, settings: GroupOutline.Settings()) == once)
        #expect(outlines(GroupOutline.rewritten(once, frames: rows, settings: nil)).isEmpty)
        #expect(GroupOutline.rewritten(once, frames: rows, settings: nil) == list)
    }

    @Test func theDocumentKeepsOutlinesWithTheirCardsAndUndoesInOneStep() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let tab = try #require(skin.currentTab)
        skin.setQLinkFrames(QLinks.groupBounds(rows: true).compactMap(RectString.parse), for: tab)
        func made() -> [SceneNode] { (skin.currentTab?.nodes ?? []).filter(\.isGroupOutline) }
        #expect(made().isEmpty)

        skin.setGroupOutline(GroupOutline.Settings())
        let first = made()
        #expect(!first.isEmpty)
        #expect(skin.groupOutline != nil)

        // Moving a card moves its outline with it.
        let nodes = try #require(skin.currentTab).nodes
        let candidates = nodes.filter { $0.depth == 0 && !$0.isGroupOutline && $0.type != "Image" && $0.type != "Focus" }
        let card = try #require(candidates.first)
        skin.move(ids: [card.id], by: CGSize(width: 0, height: 150))
        #expect(made().map(\.rect) != first.map(\.rect))
        skin.undo()
        #expect(made().map(\.rect) == first.map(\.rect))

        skin.setGroupOutline(nil)
        #expect(made().isEmpty)
        skin.undo()
        #expect(!made().isEmpty && skin.groupOutline != nil)
    }

    @Test func outlinesAreNotPickedByAClickOnThePage() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let tab = try #require(skin.currentTab)
        skin.setQLinkFrames(QLinks.groupBounds(rows: true).compactMap(RectString.parse), for: tab)
        skin.setGroupOutline(GroupOutline.Settings())
        for outline in try #require(skin.currentTab).nodes.filter(\.isGroupOutline) {
            #expect(skin.hitTest(CGPoint(x: outline.rect.midX, y: outline.rect.minY + 1))?.isGroupOutline != true)
        }
    }
}
