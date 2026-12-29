//
//  SkinDocument+QLinks.swift
//  MPC UI Studio
//
//  Editing a page's Q-Link assignments and bank direction. Every change is one undo step and goes
//  through the same save as the skin.
//

import CoreGraphics
import Foundation

extension SkinDocument {

    var hasQLinks: Bool { qlinks != nil }

    func qlinkDirection(for tab: SkinTab) -> BankDirection? { qlinks.flatMap { QLinks.direction(in: $0, for: tab) } }
    func qlinkAssignments(for tab: SkinTab) -> [Int]? { qlinks.flatMap { QLinks.assignments(in: $0, for: tab) } }

    /// Make sure `tab` has a map entry (created with the knobs that sit next to its controls).
    private static func ensureEntry(_ q: inout JSON, for tab: SkinTab) -> Int {
        if let i = QLinks.entryIndex(in: q, for: tab) { return i }
        var map = q.value(at: [.key("Screen Mode Q-Links"), .key("map")])?.arrayValue ?? []
        map.append(QLinks.entry(for: tab, direction: .column, assignments: QLinks.matching(tab)))
        q.setValue(.array(map), at: [.key("Screen Mode Q-Links"), .key("map")])
        return map.count - 1
    }

    private static func entryPath(_ i: Int) -> JSONPath { [.key("Screen Mode Q-Links"), .key("map"), .index(i)] }

    /// Group the knobs by rows or columns. The dashed focus rectangles on the page follow.
    func setQLinkDirection(_ direction: BankDirection, for tab: SkinTab) {
        edit({ tree in
            tree.setValue(.array(QLinks.groupBounds(rows: direction.isRows).map(JSON.string)),
                          at: tab.tabPath + [.key("qlinkBoundsData")])
        }, qlinks: { q in
            let i = Self.ensureEntry(&q, for: tab)
            q.setValue(.string(direction.rawValue), at: Self.entryPath(i) + [.key("Bank Direction")])
        })
    }

    /// Replace the page's focus frames (the dashed rectangles), as one undo step.
    func setQLinkFrames(_ frames: [CGRect], for tab: SkinTab) {
        // Frames stay on the page and never shrink below 12 px.
        let page = tab.canvas
        let kept = frames.map { f -> CGRect in
            let w = min(max(12, f.width), page.width), h = min(max(12, f.height), page.height)
            return CGRect(x: min(max(0, f.minX), page.width - w), y: min(max(0, f.minY), page.height - h), width: w, height: h)
        }
        frameSelection = frameSelection.filter { kept.indices.contains($0) }
        edit { tree in
            tree.setValue(.array(kept.map { JSON.string(RectString.format($0)) }), at: tab.tabPath + [.key("qlinkBoundsData")])
        }
    }

    /// Q-Link `number` (1...16) edits parameter `parameter` (-1 = none).
    func setQLink(_ number: Int, to parameter: Int, for tab: SkinTab) {
        guard (1...16).contains(number) else { return }
        edit({ _ in }, qlinks: { q in
            let i = Self.ensureEntry(&q, for: tab)
            q.setValue(.int(parameter), at: Self.entryPath(i) + [.key("Q-Links"), .key("Q-Link \(number)")])
        })
    }

    /// Put every Q-Link on the control beside it (slot row r, column c = Q-Link 13 + c - 4r).
    func matchQLinksToLayout(for tab: SkinTab) {
        let wanted = QLinks.matching(tab)
        edit({ _ in }, qlinks: { q in
            let i = Self.ensureEntry(&q, for: tab)
            for n in 1...16 { q.setValue(.int(wanted[n - 1]), at: Self.entryPath(i) + [.key("Q-Links"), .key("Q-Link \(n)")]) }
        })
    }

    func clearQLinks(for tab: SkinTab) {
        edit({ _ in }, qlinks: { q in
            let i = Self.ensureEntry(&q, for: tab)
            for n in 1...16 { q.setValue(.int(-1), at: Self.entryPath(i) + [.key("Q-Links"), .key("Q-Link \(n)")]) }
        })
    }

    /// Two knobs trade parameters.
    func swapQLinks(_ a: Int, _ b: Int, for tab: SkinTab) {
        guard let current = qlinkAssignments(for: tab), (1...16).contains(a), (1...16).contains(b), a != b else { return }
        edit({ _ in }, qlinks: { q in
            let i = Self.ensureEntry(&q, for: tab)
            q.setValue(.int(current[b - 1]), at: Self.entryPath(i) + [.key("Q-Links"), .key("Q-Link \(a)")])
            q.setValue(.int(current[a - 1]), at: Self.entryPath(i) + [.key("Q-Links"), .key("Q-Link \(b)")])
        })
    }
}
