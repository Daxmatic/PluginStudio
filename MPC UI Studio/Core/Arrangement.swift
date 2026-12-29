//
//  Arrangement.swift
//  MPC UI Studio
//
//  Aligning and spacing components. Each component (a widget with the parts that belong to it) is one
//  rigid unit: its parts always move by the same amount, so a row or column keeps its shape.
//

import CoreGraphics
import Foundation

nonisolated enum AlignEdge: Sendable {
    case left, centre, right, top, middle, bottom
}

nonisolated enum Arrangement {

    /// How far each rect must move so they share `edge` of their common outline.
    static func align(_ rects: [CGRect], to edge: AlignEdge) -> [CGSize] {
        guard let first = rects.first else { return [] }
        let union = rects.reduce(first) { $0.union($1) }
        return rects.map { r in
            switch edge {
            case .left: CGSize(width: union.minX - r.minX, height: 0)
            case .centre: CGSize(width: union.midX - r.midX, height: 0)
            case .right: CGSize(width: union.maxX - r.maxX, height: 0)
            case .top: CGSize(width: 0, height: union.minY - r.minY)
            case .middle: CGSize(width: 0, height: union.midY - r.midY)
            case .bottom: CGSize(width: 0, height: union.maxY - r.maxY)
            }
        }
    }

    /// How far each rect must move so the gaps between neighbours are equal along `horizontal`.
    /// The outermost two stay where they are.
    static func distribute(_ rects: [CGRect], horizontal: Bool) -> [CGSize] {
        guard rects.count > 2 else { return rects.map { _ in .zero } }
        func lo(_ r: CGRect) -> CGFloat { horizontal ? r.minX : r.minY }
        func size(_ r: CGRect) -> CGFloat { horizontal ? r.width : r.height }
        let order = rects.indices.sorted { lo(rects[$0]) < lo(rects[$1]) }
        let total = order.reduce(CGFloat(0)) { $0 + size(rects[$1]) }
        let first = rects[order[0]], last = rects[order[order.count - 1]]
        let span = (horizontal ? last.maxX : last.maxY) - lo(first)
        let gap = (span - total) / CGFloat(order.count - 1)
        var moves = [CGSize](repeating: .zero, count: rects.count)
        var cursor = lo(first)
        for index in order {
            let delta = cursor - lo(rects[index])
            moves[index] = horizontal ? CGSize(width: delta, height: 0) : CGSize(width: 0, height: delta)
            cursor += size(rects[index]) + gap
        }
        return moves
    }
}

extension SkinDocument {

    /// A component and the parts that belong to it, moved as one.
    struct Unit {
        let members: [SceneNode]
        var rect: CGRect { members.dropFirst().reduce(members[0].rect) { $0.union($1.rect) } }
    }

    /// The movable components among `nodes`, one unit each, in file order.
    func units(of nodes: [SceneNode]) -> [Unit] {
        componentTops(of: nodes).compactMap { top in
            let members = ([top] + companions(of: top)).filter(canMove)
            return members.isEmpty ? nil : Unit(members: members)
        }
    }

    func align(_ nodes: [SceneNode], to edge: AlignEdge) {
        apply(Arrangement.align(units(of: nodes).map(\.rect), to: edge), to: units(of: nodes))
    }

    func distribute(_ nodes: [SceneNode], horizontal: Bool) {
        let all = units(of: nodes)
        apply(Arrangement.distribute(all.map(\.rect), horizontal: horizontal), to: all)
    }

    private func apply(_ moves: [CGSize], to units: [Unit]) {
        guard moves.count == units.count, moves.contains(where: { abs($0.width) > 0.01 || abs($0.height) > 0.01 }) else { return }
        beginGesture()
        for (unit, move) in zip(units, moves) {
            for member in unit.members { setRect(id: member.id, to: member.rect.offsetBy(dx: move.width, dy: move.height)) }
        }
        endGesture()
    }
}
