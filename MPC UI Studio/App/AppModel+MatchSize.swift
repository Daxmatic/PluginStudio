//
//  AppModel+MatchSize.swift
//  MPC UI Studio
//
//  Making the selected components the same size, so a row of cards looks even.
//

import CoreGraphics
import Foundation

extension AppModel {

    /// The size most of `sizes` have (to the pixel); the first one wins a tie, so with two different sizes the first stays.
    nonisolated static func commonSize(of sizes: [CGSize]) -> CGSize? {
        var counts: [CGSize: Int] = [:]
        let rounded = sizes.map { CGSize(width: $0.width.rounded(), height: $0.height.rounded()) }
        for size in rounded { counts[size, default: 0] += 1 }
        guard let best = counts.values.max() else { return nil }
        return rounded.first { counts[$0] == best }
    }

    /// Resize each selected component to the size most of them have. Shared components (cards made of a reusable
    /// definition) are redrawn at the new size, and every use of the same definition follows. Plain widgets and
    /// components made of several parts keep their size and are counted. One undo step.
    @discardableResult
    func matchSizes(of nodes: [SceneNode]) -> (matched: Int, skipped: Int) {
        guard let skin, skin.isEditable else { return (0, 0) }
        let units = skin.units(of: nodes)
        guard units.count > 1, let target = Self.commonSize(of: units.map { $0.rect.size }) else { return (0, 0) }
        let mark = skin.undoMark
        var matched = 0, skipped = 0
        var problems: [String] = []
        for unit in units {
            guard let top = unit.members.first.flatMap({ skin.node(id: $0.id) }) else { continue }
            if abs(top.rect.width - target.width) < 1, abs(top.rect.height - target.height) < 1, unit.members.count == 1 { continue }
            if unit.members.count == 1, top.isContainer, !top.isImported, let result = resizeSharedComponent(top, to: target) {
                matched += 1
                problems += result.problems
            } else {
                skipped += 1
            }
        }
        skin.collapseUndo(since: mark)
        let size = "\(Int(target.width)) × \(Int(target.height))"
        statusMessage = (skipped == 0 ? "Matched \(matched) component\(matched == 1 ? "" : "s") to \(size)"
            : "Matched \(matched) to \(size); \(skipped) can't be resized this way (plain widgets or multi-part components)")
            + Self.problemNote(problems)
        return (matched, skipped)
    }
}
