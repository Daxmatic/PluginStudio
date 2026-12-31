//
//  PageMove.swift
//  MPC UI Studio
//
//  Moving components to another page: where on the destination page they land. A page's 4 x 4 slot grid
//  decides it. "First free slots" puts each component on the first free block of slots of its own shape
//  (reading order, so the order on the old page is kept); "Slot" puts the whole selection with its top-left
//  slot on a chosen slot; "Same place" keeps every position. A component keeps its offset inside its slots.
//

import CoreGraphics
import Foundation

nonisolated enum PageMove {

    enum Placement: Hashable, Sendable {
        case samePlace
        case firstFreeSlots
        /// The selection's top-left slot goes here (rows and columns 0...3, row 0 on top).
        case slot(row: Int, column: Int)
        /// Each component in the slots of its twin (Osc B Pitch where Osc A Pitch is); those without one go to the
        /// first free slots.
        case twinSlots
    }

    struct Plan: Equatable, Sendable {
        /// How far each component moves, in the order the components were given.
        var offsets: [CGSize]
        /// With a chosen slot: how many components land on slots already in use.
        var overlaps = 0
    }

    enum Failure: Error, Equatable, Sendable {
        case noRoom(needed: Int, free: Int)
        case outsideGrid
    }

    static let columns = 4, rows = 4

    /// The slots (row * 4 + column) the components in `rects` cover.
    static func occupiedSlots(_ rects: [CGRect]) -> Set<Int> {
        var used = Set<Int>()
        for rect in rects {
            guard let area = SlotGrid.area(for: rect) else { continue }
            used.formUnion(cells(of: area))
        }
        return used
    }

    private static func cells(of area: SlotGrid.Area) -> Set<Int> {
        Set(area.rows.flatMap { r in area.columns.map { r * columns + $0 } })
    }

    /// Where the components covering `units` (one rect each: the component and its parts together) go on a page
    /// whose existing components cover `occupied`.
    /// `twinAreas` (for `.twinSlots`): per unit, the slots of its twin, or nil.
    static func plan(units: [CGRect], placement: Placement, occupied: [CGRect], twinAreas: [SlotGrid.Area?] = []) -> Result<Plan, Failure> {
        let zero = [CGSize](repeating: .zero, count: units.count)
        let areas = units.map { SlotGrid.area(for: $0) }
        let used = occupiedSlots(occupied)

        switch placement {
        case .samePlace:
            return .success(Plan(offsets: zero))

        case .twinSlots:
            var offsets = zero
            var overlaps = 0
            var taken = used
            var rest: [Int] = []
            for index in areas.indices {
                guard let area = areas[index] else { continue }
                if twinAreas.indices.contains(index), let twin = twinAreas[index],
                   twin.columns.count == area.columns.count, twin.rows.count == area.rows.count {
                    if !cells(of: twin).isDisjoint(with: used) { overlaps += 1 }
                    taken.formUnion(cells(of: twin))
                    offsets[index] = CGSize(width: twin.rect.minX - area.rect.minX, height: twin.rect.minY - area.rect.minY)
                } else {
                    rest.append(index)
                }
            }
            for index in rest {
                guard let area = areas[index], let block = firstFreeBlock(columns: area.columns.count, rows: area.rows.count, taken: taken) else {
                    return .failure(.noRoom(needed: rest.count, free: self.columns * self.rows - taken.count))
                }
                taken.formUnion(cells(of: block))
                offsets[index] = CGSize(width: block.rect.minX - area.rect.minX, height: block.rect.minY - area.rect.minY)
            }
            return .success(Plan(offsets: offsets, overlaps: overlaps))

        case .firstFreeSlots:
            var taken = used
            var offsets = zero
            // Reading order: top row first, then left to right.
            let order = areas.indices.filter { areas[$0] != nil }.sorted {
                let a = areas[$0]!, b = areas[$1]!
                return (a.rows.lowerBound, a.columns.lowerBound) < (b.rows.lowerBound, b.columns.lowerBound)
            }
            let needed = order.reduce(0) { $0 + cells(of: areas[$1]!).count }
            for index in order {
                guard let area = areas[index], let block = firstFreeBlock(columns: area.columns.count, rows: area.rows.count, taken: taken) else {
                    return .failure(.noRoom(needed: needed, free: self.columns * self.rows - used.count))
                }
                taken.formUnion(cells(of: block))
                offsets[index] = CGSize(width: block.rect.minX - area.rect.minX, height: block.rect.minY - area.rect.minY)
            }
            return .success(Plan(offsets: offsets))

        case .slot(let row, let column):
            guard let top = areas.compactMap({ $0?.rows.lowerBound }).min(), let left = areas.compactMap({ $0?.columns.lowerBound }).min() else {
                return .success(Plan(offsets: zero))
            }
            let dr = row - top, dc = column - left
            var offsets = zero
            var overlaps = 0
            for index in areas.indices {
                guard let area = areas[index] else { continue }
                let rowsNow = (area.rows.lowerBound + dr)...(area.rows.upperBound + dr)
                let columnsNow = (area.columns.lowerBound + dc)...(area.columns.upperBound + dc)
                guard rowsNow.lowerBound >= 0, rowsNow.upperBound < self.rows,
                      columnsNow.lowerBound >= 0, columnsNow.upperBound < columns else { return .failure(.outsideGrid) }
                let moved = SlotGrid.Area(columns: columnsNow, rows: rowsNow)
                if !cells(of: moved).isDisjoint(with: used) { overlaps += 1 }
                offsets[index] = CGSize(width: moved.rect.minX - area.rect.minX, height: moved.rect.minY - area.rect.minY)
            }
            return .success(Plan(offsets: offsets, overlaps: overlaps))
        }
    }

    /// Moving aside: where each block in `blocks` (things in the way) goes, at the first free block of its shape
    /// not in `blocked` (where the moved components land) or `occupied` (everything else on the page). Nil for a
    /// block with no room; it stays where it is.
    static func moveAside(_ blocks: [SlotGrid.Area], blocked: Set<Int>, occupied: Set<Int>) -> [SlotGrid.Area?] {
        var taken = blocked.union(occupied)
        return blocks.map { block in
            guard let free = firstFreeBlock(columns: block.columns.count, rows: block.rows.count, taken: taken) else { return nil }
            taken.formUnion(cells(of: free))
            return free
        }
    }

    static func cellsOf(_ area: SlotGrid.Area) -> Set<Int> { cells(of: area) }

    private static func firstFreeBlock(columns width: Int, rows height: Int, taken: Set<Int>) -> SlotGrid.Area? {
        guard width <= columns, height <= rows else { return nil }
        for r in 0...(rows - height) {
            for c in 0...(columns - width) {
                let area = SlotGrid.Area(columns: c...(c + width - 1), rows: r...(r + height - 1))
                if cells(of: area).isDisjoint(with: taken) { return area }
            }
        }
        return nil
    }
}
