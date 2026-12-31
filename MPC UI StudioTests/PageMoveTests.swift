import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct PageMoveTests {

    private func slot(_ row: Int, _ column: Int) -> CGRect {
        CGRect(x: QLinks.slotX[column], y: QLinks.slotY[row], width: 278, height: 107)
    }

    // MARK: Where the components land

    @Test func firstFreeSlotsFillTheGapsInReadingOrder() throws {
        // Row 0 columns 0-1 are used; two components from row 2 go to the next free slots.
        let plan = try PageMove.plan(units: [slot(2, 0), slot(2, 1)], placement: .firstFreeSlots,
                                     occupied: [slot(0, 0), slot(0, 1)]).get()
        #expect(plan.offsets == [CGSize(width: QLinks.slotX[2] - QLinks.slotX[0], height: QLinks.slotY[0] - QLinks.slotY[2]),
                                 CGSize(width: QLinks.slotX[3] - QLinks.slotX[1], height: QLinks.slotY[0] - QLinks.slotY[2])])
    }

    @Test func aBlockOfTwoNeedsTwoFreeSlotsNextToEachOther() throws {
        let wide = CGRect(x: QLinks.slotX[0], y: QLinks.slotY[2], width: QLinks.slotX[1] + 278 - QLinks.slotX[0], height: 107)
        // Row 0 has a gap in column 1 only, so the first block of two is in row 1.
        let plan = try PageMove.plan(units: [wide], placement: .firstFreeSlots,
                                     occupied: [slot(0, 0), slot(0, 2), slot(0, 3)]).get()
        #expect(plan.offsets == [CGSize(width: 0, height: QLinks.slotY[1] - QLinks.slotY[2])])
    }

    @Test func aFullPageHasNoRoom() {
        let all = (0..<4).flatMap { r in (0..<4).map { slot(r, $0) } }
        let result = PageMove.plan(units: [slot(1, 1)], placement: .firstFreeSlots, occupied: all)
        #expect(result == .failure(.noRoom(needed: 1, free: 0)))
    }

    @Test func aChosenSlotMovesTheWholeSelectionAsOneBlock() throws {
        let plan = try PageMove.plan(units: [slot(1, 1), slot(1, 2)], placement: .slot(row: 3, column: 0), occupied: [slot(3, 1)]).get()
        #expect(plan.offsets == [CGSize(width: QLinks.slotX[0] - QLinks.slotX[1], height: QLinks.slotY[3] - QLinks.slotY[1]),
                                 CGSize(width: QLinks.slotX[1] - QLinks.slotX[2], height: QLinks.slotY[3] - QLinks.slotY[1])])
        #expect(plan.overlaps == 1)     // the second one lands on the used slot (3, 1)
        #expect(PageMove.plan(units: [slot(1, 1), slot(1, 2)], placement: .slot(row: 0, column: 3), occupied: []) == .failure(.outsideGrid))
    }

    @Test func theSamePlaceMovesNothing() throws {
        let plan = try PageMove.plan(units: [slot(0, 0)], placement: .samePlace, occupied: [slot(0, 0)]).get()
        #expect(plan.offsets == [.zero])
    }

    // MARK: In a skin

    private func document() throws -> SkinDocument {
        let skin = SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-move-\(UUID().uuidString)"))
        for (parameter, column) in [(7, 0), (8, 1)] {
            let rect = slot(2, column)
            skin.addComponent(GeneratedComponent(entries: [
                EntryBuilder.entry(name: "knob \(parameter)", type: "Knob", data: .object(JSONObject(pairs: [("version", .int(1))])),
                                   rect: rect, parameter: parameter)], bounds: rect))
        }
        let tab = try #require(skin.currentTab)
        skin.setQLinkFrames(QLinks.groupBounds(rows: true).compactMap(RectString.parse), for: tab)
        skin.edit({ _ in }, qlinks: { _ in })          // starts the Q-Links: the knob beside each control edits it
        skin.addSubPage(toFunctionKey: 0, named: "Sub 2")
        skin.currentTabIndex = 0
        return skin
    }

    @Test func componentsMoveToTheNextFreeSlotsWithTheirQLinksAndUndoInOneStep() throws {
        let skin = try document()
        let source = try #require(skin.currentTab), destination = skin.tabs[1]
        #expect(skin.qlinkAssignments(for: source)?[4] == 7)        // Q-Link 5 is beside slot (2, 0)
        let nodes = source.nodes.filter { $0.depth == 0 && $0.handle != nil }
        #expect(nodes.count == 2)

        let outcome = skin.moveToPage(nodes, to: destination, placement: .firstFreeSlots)
        guard case .moved(let result) = outcome else { Issue.record("not moved: \(outcome)"); return }
        #expect(result.moved == 2)
        #expect(result.copiedFrames)

        let after = skin.tabs[1].nodes.filter { $0.depth == 0 && $0.handle != nil }
        #expect(after.map(\.name) == ["knob 7", "knob 8"])
        #expect(after.map(\.rect.origin) == [CGPoint(x: QLinks.slotX[0], y: QLinks.slotY[0]), CGPoint(x: QLinks.slotX[1], y: QLinks.slotY[0])])
        #expect(skin.tabs[0].nodes.filter { $0.handle != nil }.isEmpty)
        #expect(skin.tabs[1].qlinkBounds.count == 4)                // the new page got the old page's Q-Link areas
        // The knobs went with them: freed beside the old slots, set beside the new ones (Q-Link 13 and 14).
        let was = try #require(skin.qlinkAssignments(for: skin.tabs[0])), now = try #require(skin.qlinkAssignments(for: skin.tabs[1]))
        #expect(was[4] == -1 && was[5] == -1)
        #expect(now[12] == 7 && now[13] == 8)

        skin.undo()
        #expect(skin.tabs[0].nodes.filter { $0.handle != nil }.count == 2)
        #expect(skin.tabs[1].nodes.filter { $0.handle != nil }.isEmpty)
        #expect(skin.qlinkAssignments(for: skin.tabs[0])?[4] == 7)
    }

    @Test func aPageCannotReceiveItsOwnComponents() throws {
        let skin = try document()
        let source = try #require(skin.currentTab)
        let nodes = source.nodes.filter { $0.depth == 0 && $0.handle != nil }
        #expect(skin.moveToPage(nodes, to: source, placement: .firstFreeSlots) != .moved(.init()))
        #expect(skin.pagesToMoveTo().map(\.index) == [1])
    }
}
