//
//  SkinDocument+MoveAside.swift
//  MPC UI Studio
//
//  What sits on the slot grid of a page, as blocks of slots (a card with everything on it is one block), and the
//  twins of components: Osc B Pitch is the twin of Osc A Pitch. Used to put components where their twins are, and to
//  move what is in the way aside instead of piling things on top of each other.
//

import CoreGraphics
import Foundation

/// The things on one block of slots: entries overlapping each other, with the slots they cover together.
struct SlotBlock {
    var area: SlotGrid.Area
    var nodes: [SceneNode]
    var rect: CGRect
    /// The parameter of the first control in the block.
    var parameter: Int?
}

extension SkinDocument {

    /// The blocks on the slot grid of `tab`, leaving out the entries in `excluding`.
    func slotBlocks(on tab: SkinTab, excluding: Set<String> = []) -> [SlotBlock] {
        let nodes = tab.nodes.filter {
            $0.depth == 0 && !excluding.contains($0.id) && SlotGrid.applies(to: $0) && !$0.isGroupOutline && SlotGrid.area(for: $0.rect) != nil
        }
        // Entries overlapping each other belong together.
        var groups: [(rect: CGRect, nodes: [SceneNode])] = []
        for node in nodes {
            var rect = node.rect
            var members = [node]
            var i = 0
            while i < groups.count {
                let overlap = groups[i].rect.intersection(rect)
                if !overlap.isNull, overlap.width > 1, overlap.height > 1 {
                    rect = rect.union(groups[i].rect)
                    members += groups[i].nodes
                    groups.remove(at: i)
                    i = 0
                } else {
                    i += 1
                }
            }
            groups.append((rect, members))
        }
        return groups.compactMap { group in
            guard let area = SlotGrid.area(for: group.rect) else { return nil }
            let parameter = group.nodes.lazy.compactMap { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) }.first
            return SlotBlock(area: area, nodes: group.nodes, rect: group.rect, parameter: parameter)
        }
    }

    /// The slots of the twin of the component bound to `parameter` (Osc A Pitch for Osc B Pitch), on any page but
    /// the one at `skipping`.
    func twinArea(ofParameter parameter: Int, skipping: Int? = nil) -> SlotGrid.Area? {
        guard let name = params.parameter(at: parameter)?.name, let key = PageOrganiser.twinKey(name) else { return nil }
        for tab in tabs where tab.index != skipping {
            for block in slotBlocks(on: tab) {
                guard let other = block.parameter, other != parameter,
                      let otherName = params.parameter(at: other)?.name, let otherKey = PageOrganiser.twinKey(otherName),
                      otherKey.base == key.base, otherKey.mark != key.mark else { continue }
                return block.area
            }
        }
        return nil
    }

    /// After a component (the selection, moved by `delta`) is dropped on slots something else has: it settles into
    /// those slots, and what was there moves to the slots it came from (or, when it doesn't fit there, the first
    /// free ones), with the Q-Links of both. Returns a status line, or nil when nothing was in the way (the drop
    /// stays exactly where it was let go).
    @discardableResult
    func settleDrop(of ids: Set<String>, movedBy delta: CGSize) -> String? {
        guard isEditable, file == .touch, let tab = currentTab, delta != .zero else { return nil }
        let tops = componentTops(of: tab.nodes.filter { ids.contains($0.id) }).filter { !$0.isGroupOutline }
        guard tops.count == 1, let top = tops.first, SlotGrid.applies(to: top) else { return nil }
        let dragged = tab.nodes.filter { ids.contains($0.id) && $0.depth == 0 }
        // Parts that belong to it but were not selected stayed behind; they come along now.
        let left = companions(of: top).filter { !ids.contains($0.id) }
        let draggedIDs = Set(dragged.map(\.id)), leftIDs = Set(left.map(\.id))
        guard !dragged.isEmpty else { return nil }
        let draggedNow = dragged.dropFirst().reduce(dragged[0].rect) { $0.union($1.rect) }
        let before = left.reduce(draggedNow.offsetBy(dx: -delta.width, dy: -delta.height)) { $0.union($1.rect) }
        guard let from = SlotGrid.area(for: before), SlotGrid.area(for: draggedNow) != nil else { return nil }

        // The slots it was dropped on: where its block's corner went, to the nearest slot, kept on the grid.
        let corner = CGPoint(x: from.rect.minX + delta.width, y: from.rect.minY + delta.height)
        let column = QLinks.slotX.indices.min { abs(QLinks.slotX[$0] - corner.x) < abs(QLinks.slotX[$1] - corner.x) } ?? 0
        let row = QLinks.slotY.indices.min { abs(QLinks.slotY[$0] - corner.y) < abs(QLinks.slotY[$1] - corner.y) } ?? 0
        let c = min(column, PageMove.columns - from.columns.count), r = min(row, PageMove.rows - from.rows.count)
        let target = SlotGrid.Area(columns: c...(c + from.columns.count - 1), rows: r...(r + from.rows.count - 1))
        guard target != from else { return nil }

        let landing = PageMove.cellsOf(target)
        let blocks = slotBlocks(on: tab, excluding: draggedIDs.union(leftIDs))
        let inWay = blocks.filter { !PageMove.cellsOf($0.area).isDisjoint(with: landing) }
        guard !inWay.isEmpty else { return nil }

        // One the same shape trades places; otherwise they go to the first free slots.
        let destinations: [SlotGrid.Area?]
        if inWay.count == 1, inWay[0].area.columns.count == from.columns.count, inWay[0].area.rows.count == from.rows.count,
           PageMove.cellsOf(from).isDisjoint(with: landing) {
            destinations = [from]
        } else {
            let others = blocks.filter { PageMove.cellsOf($0.area).isDisjoint(with: landing) }
                .reduce(into: Set<Int>()) { $0.formUnion(PageMove.cellsOf($1.area)) }
            destinations = PageMove.moveAside(inWay.map { $0.area }, blocked: landing, occupied: others)
        }

        let full = CGSize(width: target.rect.minX - from.rect.minX, height: target.rect.minY - from.rect.minY)
        var shifts: [(node: SceneNode, by: CGSize)] = dragged.map { ($0, CGSize(width: full.width - delta.width, height: full.height - delta.height)) }
        shifts += left.map { ($0, full) }
        var links: [(parameter: Int, from: Int?, to: Int?)] = []
        let parameter = (dragged + left).lazy.compactMap { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) }.first
        if let parameter {
            links.append((parameter, QLinks.link(at: CGPoint(x: from.rect.midX, y: from.rect.midY)),
                          QLinks.link(at: CGPoint(x: target.rect.midX, y: target.rect.midY))))
        }
        var aside = 0
        for (block, destination) in zip(inWay, destinations) {
            guard let destination else { continue }
            aside += 1
            let offset = CGSize(width: destination.rect.minX - block.area.rect.minX, height: destination.rect.minY - block.area.rect.minY)
            shifts += block.nodes.map { ($0, offset) }
            if let p = block.parameter {
                links.append((p, QLinks.link(at: CGPoint(x: block.area.rect.midX, y: block.area.rect.midY)),
                              QLinks.link(at: CGPoint(x: destination.rect.midX, y: destination.rect.midY))))
            }
        }
        guard aside > 0 else { return nil }

        applySlotMoves(shifts, links: links, on: tab)
        return aside == 1 && destinations.first == from ? "Swapped places with what was there" : "Moved \(aside) component\(aside == 1 ? "" : "s") aside to make room"
    }

    /// Shift page entries on `tab` (one undo step), and move the Q-Link knobs of `links` along: a knob follows its
    /// control only when it was beside it and edited it, and never takes over a knob that edits something else.
    func applySlotMoves(_ shifts: [(node: SceneNode, by: CGSize)], links: [(parameter: Int, from: Int?, to: Int?)], on tab: SkinTab) {
        edit({ tree in
            for (node, by) in shifts where node.boundsKind == "Absolute" && by != .zero {
                let path = node.path + [.key("bounds"), .key("bounds")]
                guard let text = tree.value(at: path)?.stringValue, var rect = RectString.parse(text) else { continue }
                rect.origin.x += by.width
                rect.origin.y += by.height
                tree.setValue(.string(RectString.format(rect)), at: path)
            }
        }, qlinks: hasQLinks ? { q in
            let i = Self.ensureEntry(&q, for: tab)
            func path(_ n: Int) -> JSONPath { Self.entryPath(i) + [.key("Q-Links"), .key("Q-Link \(n)")] }
            let following = links.filter { link in link.from.map { q.value(at: path($0))?.intValue == link.parameter } ?? false }
            for link in following { if let old = link.from { q.setValue(.int(-1), at: path(old)) } }
            for link in following { if let new = link.to, (q.value(at: path(new))?.intValue ?? -1) == -1 { q.setValue(.int(link.parameter), at: path(new)) } }
        } : nil)
    }
}
