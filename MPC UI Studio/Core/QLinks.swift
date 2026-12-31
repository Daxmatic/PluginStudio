//
//  QLinks.swift
//  MPC UI Studio
//
//  Q-Links.json: which parameter each of the 16 hardware knobs edits on each page, and in which
//  order a smaller controller banks through them (Bank Direction). The format is described in the
//  Plugin Builder SDK's docs/ui-reference.md, section 8. This file only reads and rewrites the
//  JSON; the Studio's Q-Links panel drives it.
//

import CoreGraphics
import Foundation

nonisolated enum BankDirection: String, CaseIterable, Identifiable, Sendable {
    // Declared in the order the Q-Links panel lists them.
    case rowTopDown = "RowTopDown", row = "Row", column = "Column", columnBottomUp = "ColumnBottomUp"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .column: "Columns, top to bottom"
        case .columnBottomUp: "Columns, bottom to top"
        case .row: "Rows, bottom row first"
        case .rowTopDown: "Rows, top row first"
        }
    }

    var isRows: Bool { self == .row || self == .rowTopDown }
}

nonisolated enum QLinks {

    /// The knobs as they sit on the MPC, top row first: Q-Link 13..16, 9..12, 5..8, 1..4.
    static let physicalRows: [[Int]] = [[13, 14, 15, 16], [9, 10, 11, 12], [5, 6, 7, 8], [1, 2, 3, 4]]

    // The generator's slot grid (docs/ui-reference.md 1.4).
    static let slotX: [CGFloat] = [23, 343, 663, 983]
    static let slotY: [CGFloat] = [45, 196, 346, 497]

    // MARK: Reading

    /// Tab and sub-tab are 1-based, in function-key order.
    static func key(for tab: SkinTab) -> (tab: Int, sub: Int) { (tab.fnKeyIndex + 1, tab.fnKeySubIndex + 1) }

    private static let mapPath: JSONPath = [.key("Screen Mode Q-Links"), .key("map")]

    static func entryIndex(in root: JSON, for tab: SkinTab) -> Int? {
        let k = key(for: tab)
        return root.value(at: mapPath)?.arrayValue?.firstIndex {
            $0["Tab"]?.intValue == k.tab && $0["SubTab"]?.intValue == k.sub
        }
    }

    static func direction(in root: JSON, for tab: SkinTab) -> BankDirection? {
        guard let i = entryIndex(in: root, for: tab),
              let text = root.value(at: mapPath + [.index(i), .key("Bank Direction")])?.stringValue else { return nil }
        return BankDirection(rawValue: text)
    }

    /// Parameter index per Q-Link 1...16 (index 0 is Q-Link 1); -1 = unassigned. Nil if the page has no entry.
    static func assignments(in root: JSON, for tab: SkinTab) -> [Int]? {
        guard let i = entryIndex(in: root, for: tab) else { return nil }
        return (1...16).map { root.value(at: mapPath + [.index(i), .key("Q-Links"), .key("Q-Link \($0)")])?.intValue ?? -1 }
    }

    // MARK: Building

    /// A complete Q-Links.json for a skin that has none: the pages' own positions decide the knobs.
    static func blank(for tabs: [SkinTab]) -> JSON {
        var entries: [JSON] = []
        for tab in tabs {
            entries.append(entry(for: tab, direction: .column, assignments: matching(tab)))
        }
        let program = JSON.object(JSONObject(pairs: (1...16).map { ("Q-Link \($0)", JSON.int($0 - 1)) }))
        return .object(JSONObject(pairs: [
            ("version", .int(4)),
            ("info", .object(JSONObject(pairs: [("version", .int(1)), ("type", .string("CompleteDescription"))]))),
            ("Screen Mode Q-Links", .object(JSONObject(pairs: [("version", .int(4)), ("map", .array(entries))]))),
            ("Program Mode Q-Links", program)
        ]))
    }

    static func entry(for tab: SkinTab, direction: BankDirection, assignments: [Int]) -> JSON {
        let k = key(for: tab)
        return .object(JSONObject(pairs: [
            ("Tab", .int(k.tab)), ("SubTab", .int(k.sub)), ("Bank Direction", .string(direction.rawValue)),
            ("Q-Links", .object(JSONObject(pairs: (1...16).map { ("Q-Link \($0)", JSON.int(assignments[$0 - 1])) })))
        ]))
    }

    /// Focus rectangles for four groups: four columns or four rows of the slot grid.
    static func groupBounds(rows: Bool) -> [String] {
        rows
            ? slotY.map { "13 \(Int($0) - 10) 1254 127" }
            : slotX.map { "\(Int($0) - 10) 35 298 579" }
    }

    /// `frame` after the outline `old` that holds it has been stretched into `new`: position and size scale with it.
    static func stretched(_ frame: CGRect, from old: CGRect, to new: CGRect) -> CGRect {
        guard old.width > 0, old.height > 0 else { return frame }
        let sx = new.width / old.width, sy = new.height / old.height
        return CGRect(x: new.minX + (frame.minX - old.minX) * sx, y: new.minY + (frame.minY - old.minY) * sy,
                      width: frame.width * sx, height: frame.height * sy)
    }

    static let maxAreas = 4
    private static let pad: CGFloat = 10
    private static let slotW: CGFloat = 278, slotH: CGFloat = 107

    /// The frame around row (or column) `group` of the slot grid, `pad` px around its slots from `lo` to `hi`.
    private static func area(group: Int, lo: Int, hi: Int, rows: Bool) -> CGRect {
        if rows {
            return CGRect(x: slotX[lo] - pad, y: slotY[group] - pad,
                          width: slotX[hi] + slotW - slotX[lo] + 2 * pad, height: slotH + 2 * pad)
        }
        return CGRect(x: slotX[group] - pad, y: slotY[lo] - pad,
                      width: slotW + 2 * pad, height: slotY[hi] + slotH - slotY[lo] + 2 * pad)
    }

    /// The frame a new area starts as: the whole next row (or column) of slots.
    static func newArea(index: Int, rows: Bool) -> CGRect {
        area(group: min(index, 3), lo: 0, hi: 3, rows: rows)
    }

    /// One frame per row (or column) that has a bound control in it, all the same length. They run the full width of the
    /// slot grid (full height for columns), or the length of the widest frame the page has now when that was changed.
    static func areasMatchingLayout(_ tab: SkinTab, rows: Bool, keeping current: [CGRect] = []) -> [CGRect] {
        var used = Set<Int>()   // row * 4 + column
        for node in tab.nodes where node.depth == 0 && node.handle != nil {
            let p = node.rect.origin
            for r in 0..<4 { for c in 0..<4 where p.x >= slotX[c] - 2 && p.y >= slotY[r] - 2 && p.x < slotX[c] + slotW && p.y < slotY[r] + slotH {
                used.insert(r * 4 + c)
            } }
        }
        let groups = (0..<4).filter { g in (0..<4).contains { k in used.contains(rows ? g * 4 + k : k * 4 + g) } }
        let standard = area(group: 0, lo: 0, hi: 3, rows: rows)
        // The length of a frame runs along x for rows and along y for columns.
        let widest = current.max { (rows ? $0.width : $0.height) < (rows ? $1.width : $1.height) }
        let span = widest ?? standard
        return (groups.isEmpty ? Array(0..<4) : groups).map { g in
            let frame = area(group: g, lo: 0, hi: 3, rows: rows)
            return rows ? CGRect(x: span.minX, y: frame.minY, width: span.width, height: frame.height)
                        : CGRect(x: frame.minX, y: span.minY, width: frame.width, height: span.height)
        }
    }

    /// The knob that sits beside a control centred at `centre`: slot row r, column c = Q-Link 13 + c - 4r.
    /// Nil for a point outside the slot area (the header, the Q-Link sidebar).
    static func link(at centre: CGPoint) -> Int? {
        guard centre.x < MPCScreen.qlinkSidebarX, centre.y > 35, centre.y < 614 else { return nil }
        let column = slotX.indices.min { abs(slotX[$0] + 139 - centre.x) < abs(slotX[$1] + 139 - centre.x) } ?? 0
        let row = slotY.indices.min { abs(slotY[$0] + 53 - centre.y) < abs(slotY[$1] + 53 - centre.y) } ?? 0
        return 13 + column - 4 * row
    }

    /// The knob next to each control edits it: a control in slot row r, column c gets Q-Link 13 + c - 4r.
    static func matching(_ tab: SkinTab) -> [Int] {
        var result = [Int](repeating: -1, count: 16)
        for node in tab.nodes where node.depth == 0 {
            guard let handle = node.handle, let parameter = ParameterTable.parameterIndex(of: handle),
                  let link = link(at: CGPoint(x: node.rect.midX, y: node.rect.midY)) else { continue }
            if result[link - 1] == -1 { result[link - 1] = parameter }
        }
        return result
    }
}
