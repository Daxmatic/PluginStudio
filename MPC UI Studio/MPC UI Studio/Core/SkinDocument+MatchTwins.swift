//
//  SkinDocument+MatchTwins.swift
//  MPC UI Studio
//
//  Match twins: lay the page out like the page of its twins. Every component whose twin is on another page (Osc B
//  Pitch, with Osc A Pitch on F1) goes to the slots its twin has there, so the Osc B page reads like the Osc A page
//  and the same knob edits the same control. What has no twin and is in the way moves to the first free slots.
//

import CoreGraphics
import Foundation

extension SkinDocument {

    struct TwinMatch: Equatable {
        /// Components that went to their twin's slots (or were already there).
        var matched = 0
        /// Components without a twin that moved aside to make room.
        var movedAside = 0
        /// Components that had to stay: no free slots for them, or their twin's slots were taken by another twin.
        var stuck = 0
    }

    /// How many components of the current page have a twin on another page.
    var twinCount: Int {
        guard file == .touch, let tab = currentTab else { return 0 }
        return slotBlocks(on: tab).filter { target(of: $0, on: tab) != nil }.count
    }

    /// Move each component of the current page to the slots of its twin on another page; one undo step.
    @discardableResult
    func matchTwins() -> TwinMatch? {
        guard isEditable, file == .touch, let tab = currentTab else { return nil }
        let blocks = slotBlocks(on: tab)
        var result = TwinMatch()

        // Where each twin goes; a second component wanting slots already promised stays where it is.
        var targets: [SlotGrid.Area?] = []
        var landing = Set<Int>()
        for block in blocks {
            if let area = target(of: block, on: tab), PageMove.cellsOf(area).isDisjoint(with: landing) {
                landing.formUnion(PageMove.cellsOf(area))
                targets.append(area)
                result.matched += 1
            } else {
                targets.append(nil)
            }
        }
        guard result.matched > 0 else { return result }

        // The rest stays unless it is in the way of a twin, which keeps the slots of everything staying taken.
        let staying = blocks.indices.filter { targets[$0] == nil }
        let inWay = staying.filter { !PageMove.cellsOf(blocks[$0].area).isDisjoint(with: landing) }
        let kept = staying.filter { PageMove.cellsOf(blocks[$0].area).isDisjoint(with: landing) }
            .reduce(into: Set<Int>()) { $0.formUnion(PageMove.cellsOf(blocks[$1].area)) }
        for (index, area) in zip(inWay, PageMove.moveAside(inWay.map { blocks[$0].area }, blocked: landing, occupied: kept)) {
            if let area {
                targets[index] = area
                result.movedAside += 1
            } else {
                result.stuck += 1
            }
        }

        var shifts: [(node: SceneNode, by: CGSize)] = []
        var links: [(parameter: Int, from: Int?, to: Int?)] = []
        for (block, target) in zip(blocks, targets) {
            guard let target, target != block.area else { continue }
            let offset = CGSize(width: target.rect.minX - block.area.rect.minX, height: target.rect.minY - block.area.rect.minY)
            shifts += block.nodes.map { ($0, offset) }
            if let parameter = block.parameter {
                links.append((parameter, QLinks.link(at: CGPoint(x: block.area.rect.midX, y: block.area.rect.midY)),
                              QLinks.link(at: CGPoint(x: target.rect.midX, y: target.rect.midY))))
            }
        }
        if !shifts.isEmpty { applySlotMoves(shifts, links: links, on: tab) }
        return result
    }

    /// The slots of `block`'s twin on another page, when they have the same shape.
    private func target(of block: SlotBlock, on tab: SkinTab) -> SlotGrid.Area? {
        guard let parameter = block.parameter, let area = twinArea(ofParameter: parameter, skipping: tab.index),
              area.columns.count == block.area.columns.count, area.rows.count == block.area.rows.count else { return nil }
        return area
    }
}
