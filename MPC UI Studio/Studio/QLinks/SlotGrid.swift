//
//  SlotGrid.swift
//  MPC UI Studio
//
//  The touch screen's 4 x 4 grid of 278 x 107 slots, one per Q-Link. A component normally fills one slot,
//  but may take a block of them (two side by side, two above each other). Its slot area is the block of
//  slots it really covers, gaps included; it should lie inside that area, and the area inside one Q-Link
//  focus group, so the frame the MPC draws when a knob is touched surrounds all of it.
//

import CoreGraphics
import Foundation

nonisolated enum SlotGrid {

    static let slotSize = CGSize(width: 278, height: 107)
    /// A slot counts as covered when the component reaches this far into it (as a share of the slot).
    static let coverShare: CGFloat = 0.4
    /// Rounding slack: this much outside the area is not worth a warning.
    static let tolerance: CGFloat = 2

    /// The whole grid, from the first slot's corner to the last one's.
    static var bounds: CGRect {
        CGRect(x: QLinks.slotX[0], y: QLinks.slotY[0],
               width: QLinks.slotX[3] + slotSize.width - QLinks.slotX[0], height: QLinks.slotY[3] + slotSize.height - QLinks.slotY[0])
    }

    struct Area: Equatable, Sendable {
        var columns: ClosedRange<Int>
        var rows: ClosedRange<Int>

        var rect: CGRect {
            let x = QLinks.slotX[columns.lowerBound], y = QLinks.slotY[rows.lowerBound]
            return CGRect(x: x, y: y, width: QLinks.slotX[columns.upperBound] + SlotGrid.slotSize.width - x,
                          height: QLinks.slotY[rows.upperBound] + SlotGrid.slotSize.height - y)
        }
        var isSingle: Bool { columns.count == 1 && rows.count == 1 }
        /// "2 × 1": columns by rows.
        var sizeText: String { "\(columns.count) × \(rows.count)" }
    }

    /// The block of slots `rect` covers. Nil for things that are not on the grid: page backgrounds and
    /// panels as large as the grid, and whatever sits in the header or the Q-Link sidebar.
    static func area(for rect: CGRect) -> Area? {
        let grid = bounds
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        guard rect.width >= 1, rect.height >= 1, grid.contains(centre),
              rect.width < grid.width * 0.75, rect.height < grid.height * 0.75 else { return nil }
        return block(for: rect)
    }

    /// The block of slots `rect` covers, whatever its size.
    private static func block(for rect: CGRect) -> Area {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        func covered(_ starts: [CGFloat], size: CGFloat, low: CGFloat, high: CGFloat, mid: CGFloat) -> ClosedRange<Int> {
            let hit = starts.indices.filter { min(high, starts[$0] + size) - max(low, starts[$0]) >= size * coverShare }
            if let first = hit.first, let last = hit.last { return first...last }
            let nearest = starts.indices.min { abs(starts[$0] + size / 2 - mid) < abs(starts[$1] + size / 2 - mid) } ?? 0
            return nearest...nearest
        }
        return Area(columns: covered(QLinks.slotX, size: slotSize.width, low: rect.minX, high: rect.maxX, mid: centre.x),
                    rows: covered(QLinks.slotY, size: slotSize.height, low: rect.minY, high: rect.maxY, mid: centre.y))
    }

    /// Whether the page is laid out on the slot grid: it has Q-Link focus groups, and each one either frames a
    /// block of slots (the generator draws them 10 px around the slots) or runs down a column (or along a row)
    /// of slots, centred on it, as some templates draw narrower frames. Pages with a layout of their own, or none,
    /// are left alone by the slot rules.
    static func usesGrid(groups: [CGRect]) -> Bool {
        !groups.isEmpty && groups.allSatisfy { framesBlock($0) || followsLine($0) }
    }

    private static func framesBlock(_ group: CGRect) -> Bool {
        let inner = group.insetBy(dx: 10, dy: 10)
        let r = block(for: inner).rect
        return abs(r.minX - inner.minX) <= 4 && abs(r.minY - inner.minY) <= 4
            && abs(r.maxX - inner.maxX) <= 4 && abs(r.maxY - inner.maxY) <= 4
    }

    /// A frame down a whole column of slots (or along a whole row), centred on it.
    private static func followsLine(_ group: CGRect) -> Bool {
        let grid = bounds
        let column = group.minY <= grid.minY + 4 && group.maxY >= grid.maxY - 4
            && QLinks.slotX.contains { abs($0 + slotSize.width / 2 - group.midX) <= 4 } && group.width >= slotSize.width * 0.6
        let row = group.minX <= grid.minX + 4 && group.maxX >= grid.maxX - 4
            && QLinks.slotY.contains { abs($0 + slotSize.height / 2 - group.midY) <= 4 } && group.height >= slotSize.height * 0.6
        return column || row
    }

    /// Where a component covering `rect` belongs: its slot area, narrowed to the focus frame around it when that
    /// frame is narrower than the slots (so the frame the MPC draws surrounds the whole component).
    static func limit(for rect: CGRect, groups: [CGRect]) -> CGRect? {
        guard let area = area(for: rect) else { return nil }
        let slots = area.rect
        let centre = CGPoint(x: slots.midX, y: slots.midY)
        guard let group = groups.filter({ $0.contains(centre) }).min(by: { $0.width * $0.height < $1.width * $1.height }) else { return slots }
        let inner = slots.intersection(group)
        // A frame that cuts away much of the area is one the component crosses; that is reported on its own.
        guard !inner.isNull, inner.width >= slots.width * 0.6, inner.height >= slots.height * 0.6 else { return slots }
        return inner
    }

    /// How far `rect` reaches outside `area` at its worst side, in pixels (0 when inside).
    static func overhang(of rect: CGRect, in area: CGRect) -> CGFloat {
        max(0, area.minX - rect.minX, rect.maxX - area.maxX, area.minY - rect.minY, rect.maxY - area.maxY)
    }

    /// Whether the slot area lies inside one of the page's Q-Link focus groups. Pages without groups pass, and so
    /// does a single slot: one outside every group is a matter of Q-Link assignment, not of layout.
    static func fitsOneGroup(_ area: Area, groups: [CGRect]) -> Bool {
        area.isSingle || groups.isEmpty || groups.contains { $0.insetBy(dx: -tolerance, dy: -tolerance).contains(area.rect) }
    }

    /// Entries the slot rules apply to: visible widgets placed on the page, not focus frames or overlays.
    @MainActor
    static func applies(to node: SceneNode) -> Bool {
        node.depth == 0 && node.boundsKind == "Absolute" && node.type != "Focus" && node.category != .overlay
    }
}
