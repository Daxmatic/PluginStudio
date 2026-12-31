//
//  SkinDocument+MatchTwins.swift
//  MPC UI Studio
//
//  Match twins: twin sections laid out the same way, so the same knob edits the same control in each.
//
//  On one page with Q-Link areas (A in area 1, B in area 2), every B component goes to the place in B's area that
//  its A twin has in A's area. A section's area is the one most of its components are in, so a stray B Algorithm in
//  A's area goes home too. A twin whose partner is on another page (Osc B Pitch here, Osc A Pitch on F1) goes to
//  the slots its twin has there. What has no twin and is in the way moves to the first free slots.
//

import CoreGraphics
import Foundation

extension SkinDocument {

    struct TwinMatch: Equatable {
        /// Components that went to their twin's place (or were already there).
        var matched = 0
        /// Components without a twin that moved aside to make room.
        var movedAside = 0
        /// Components that had to stay: no free slots for them.
        var stuck = 0
    }

    /// How many components of the current page have a place to go by their twin.
    var twinCount: Int {
        guard file == .touch, let tab = currentTab else { return 0 }
        return twinTargets(for: slotBlocks(on: tab), on: tab).compactMap { $0 }.count
    }

    /// Move each component of the current page to its twin's place; one undo step.
    @discardableResult
    func matchTwins() -> TwinMatch? {
        guard isEditable, file == .touch, let tab = currentTab else { return nil }
        let blocks = slotBlocks(on: tab)
        var result = TwinMatch()

        // Those already in place keep their slots; then a component wanting slots already promised stays where it is.
        let wanted = twinTargets(for: blocks, on: tab)
        var targets = [SlotGrid.Area?](repeating: nil, count: blocks.count)
        var landing = Set<Int>()
        let inPlace = blocks.indices.filter { wanted[$0] == blocks[$0].area }
        for i in inPlace + blocks.indices.filter({ !inPlace.contains($0) }) {
            guard let area = wanted[i], PageMove.cellsOf(area).isDisjoint(with: landing) else { continue }
            landing.formUnion(PageMove.cellsOf(area))
            targets[i] = area
            result.matched += 1
        }
        guard result.matched > 0 else { return result }

        // The rest stays unless it is in the way of a twin.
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
        moveBlocks(blocks, to: targets, on: tab)
        return result
    }

    /// Shift `blocks` to `targets` (nil: stays) as one undo step, the Q-Links following.
    func moveBlocks(_ blocks: [SlotBlock], to targets: [SlotGrid.Area?], on tab: SkinTab) {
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
    }

    // MARK: Where each twin goes

    /// Per block: where its twin says it belongs, or nil. Twins on this page first, then twins on other pages.
    func twinTargets(for blocks: [SlotBlock], on tab: SkinTab) -> [SlotGrid.Area?] {
        let here = sameRegionTargets(for: blocks, on: tab)
        return blocks.indices.map { i in
            if let area = here[i] { return area }
            if here.keys.contains(i) { return nil }   // a twin section on this page that can't be matched
            guard let parameter = blocks[i].parameter, let area = twinArea(ofParameter: parameter, skipping: tab.index),
                  area.columns.count == blocks[i].area.columns.count, area.rows.count == blocks[i].area.rows.count else { return nil }
            return area
        }
    }

    /// The slots a Q-Link area frames: every slot whose middle is inside it.
    nonisolated static func region(of frame: CGRect) -> SlotGrid.Area? {
        let size = SlotGrid.slotSize
        let columns = QLinks.slotX.indices.filter { frame.contains(CGPoint(x: QLinks.slotX[$0] + size.width / 2, y: frame.midY)) }
        let rows = QLinks.slotY.indices.filter { frame.contains(CGPoint(x: frame.midX, y: QLinks.slotY[$0] + size.height / 2)) }
        guard let c0 = columns.first, let c1 = columns.last, let r0 = rows.first, let r1 = rows.last else { return nil }
        return SlotGrid.Area(columns: c0...c1, rows: r0...r1)
    }

    /// Twins on this page in different Q-Link areas: block index → its place (nil: it has twins here but no place).
    private func sameRegionTargets(for blocks: [SlotBlock], on tab: SkinTab) -> [Int: SlotGrid.Area?] {
        let regions = tab.qlinkBounds.compactMap(Self.region(of:))
        guard regions.count >= 2 else { return [:] }
        func regionIndex(_ area: SlotGrid.Area) -> Int? {
            regions.firstIndex { $0.columns.contains(area.columns.lowerBound) && $0.rows.contains(area.rows.lowerBound) }
        }
        // Each block's twin key, and the twin sets (by base) with members on this page.
        let keys: [(base: String, mark: String)?] = blocks.map { block in
            block.parameter.flatMap { params.parameter(at: $0)?.name }.flatMap(PageOrganiser.twinKey)
        }
        var marksByBase: [String: Set<String>] = [:]
        for key in keys.compactMap({ $0 }) { marksByBase[key.base, default: []].insert(key.mark) }
        // A section (all components with mark B) lives in the area most of them are in.
        var votes: [String: [Int: Int]] = [:]
        for (i, key) in keys.enumerated() {
            guard let key, (marksByBase[key.base]?.count ?? 0) >= 2, let r = regionIndex(blocks[i].area) else { continue }
            votes[key.mark, default: [:]][r, default: 0] += 1
        }
        let home: [String: Int] = votes.mapValues { counts in
            counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }!.key
        }

        var result: [Int: SlotGrid.Area?] = [:]
        for (i, key) in keys.enumerated() {
            guard let key, let marks = marksByBase[key.base], marks.count >= 2,
                  let primary = marks.min(by: Self.markOrder), let ownHome = home[key.mark] else { continue }
            if key.mark == primary { result[i] = blocks[i].area; continue }
            guard let primaryHome = home[primary], primaryHome != ownHome,
                  let partner = keys.indices.first(where: { keys[$0]?.base == key.base && keys[$0]?.mark == primary }) else {
                result[i] = .some(nil); continue
            }
            let from = regions[primaryHome], to = regions[ownHome], twin = blocks[partner].area
            // The twin's place within its area, in this section's area.
            let c = to.columns.lowerBound + twin.columns.lowerBound - from.columns.lowerBound
            let r = to.rows.lowerBound + twin.rows.lowerBound - from.rows.lowerBound
            let place = SlotGrid.Area(columns: c...(c + blocks[i].area.columns.count - 1), rows: r...(r + blocks[i].area.rows.count - 1))
            let fits = twin.columns.count == blocks[i].area.columns.count && twin.rows.count == blocks[i].area.rows.count
                && to.columns.contains(place.columns.lowerBound) && to.columns.contains(place.columns.upperBound)
                && to.rows.contains(place.rows.lowerBound) && to.rows.contains(place.rows.upperBound)
            result[i] = fits ? place : .some(nil)
        }
        return result
    }

    /// A before B, 1 before 2; digits before letters.
    private nonisolated static func markOrder(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }
}

// MARK: - Q-Links place the components

extension SkinDocument {

    /// The slot beside Q-Link `number`: row r, column c for Q-Link 13 + c - 4r.
    static func slot(ofKnob number: Int) -> (row: Int, column: Int)? {
        guard (1...16).contains(number) else { return nil }
        return (3 - (number - 1) / 4, (number - 1) % 4)
    }

    /// Q-Link `number` edits `parameter`; with `moving`, the component of that parameter on `tab` moves to the slot
    /// beside the knob, and what was there trades places with it (or, not the same size, moves to the first free
    /// slots). One undo step. Returns whether a component moved.
    @discardableResult
    func assignQLink(_ number: Int, to parameter: Int, for tab: SkinTab, moving: Bool) -> Bool {
        let mark = undoMark
        let moved = moving && parameter >= 0 && placeComponent(of: parameter, besideKnob: number, on: tab)
        setQLink(number, to: parameter, for: tab)
        collapseUndo(since: mark)
        return moved
    }

    private func placeComponent(of parameter: Int, besideKnob number: Int, on tab: SkinTab) -> Bool {
        guard isEditable, file == .touch, let slot = Self.slot(ofKnob: number) else { return false }
        let blocks = slotBlocks(on: tab)
        guard let index = blocks.firstIndex(where: { block in
            block.nodes.contains { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) == parameter }
        }) else { return false }
        let from = blocks[index].area
        // A component wider or taller than a slot starts as near the knob as the grid allows.
        let c = min(slot.column, PageMove.columns - from.columns.count), r = min(slot.row, PageMove.rows - from.rows.count)
        let target = SlotGrid.Area(columns: c...(c + from.columns.count - 1), rows: r...(r + from.rows.count - 1))
        guard target != from else { return false }

        let landing = PageMove.cellsOf(target)
        let others = blocks.indices.filter { $0 != index }
        let inWay = others.filter { !PageMove.cellsOf(blocks[$0].area).isDisjoint(with: landing) }
        var targets = [SlotGrid.Area?](repeating: nil, count: blocks.count)
        targets[index] = target
        if inWay.count == 1, blocks[inWay[0]].area.columns.count == from.columns.count,
           blocks[inWay[0]].area.rows.count == from.rows.count, PageMove.cellsOf(from).isDisjoint(with: landing) {
            targets[inWay[0]] = from
        } else {
            let kept = others.filter { !inWay.contains($0) }.reduce(into: Set<Int>()) { $0.formUnion(PageMove.cellsOf(blocks[$1].area)) }
            for (i, area) in zip(inWay, PageMove.moveAside(inWay.map { blocks[$0].area }, blocked: landing, occupied: kept)) {
                targets[i] = area
            }
        }
        moveBlocks(blocks, to: targets, on: tab)
        return true
    }
}
