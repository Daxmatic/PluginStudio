//
//  LayoutPreset.swift
//  MPC UI Studio
//
//  Ready-made Q-Link focus areas for a page: four rows, four columns, two halves or four blocks of 2 x 2 slots.
//  Each area is drawn 10 px around its slots, like the generator's own.
//

import CoreGraphics
import Foundation

nonisolated enum LayoutPreset: String, CaseIterable, Identifiable, Sendable {
    case fourRows, fourColumns, topAndBottom, leftAndRight, fourBlocks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fourRows: "4 rows of 4"
        case .fourColumns: "4 columns of 4"
        case .topAndBottom: "Top and bottom halves (2 × 8)"
        case .leftAndRight: "Left and right halves (2 × 8)"
        case .fourBlocks: "Four blocks of 2 × 2"
        }
    }

    /// The areas, as slot blocks (columns, rows).
    var areas: [SlotGrid.Area] {
        let all = 0...3, low = 0...1, high = 2...3
        switch self {
        case .fourRows: return (0...3).map { SlotGrid.Area(columns: all, rows: $0...$0) }
        case .fourColumns: return (0...3).map { SlotGrid.Area(columns: $0...$0, rows: all) }
        case .topAndBottom: return [SlotGrid.Area(columns: all, rows: low), SlotGrid.Area(columns: all, rows: high)]
        case .leftAndRight: return [SlotGrid.Area(columns: low, rows: all), SlotGrid.Area(columns: high, rows: all)]
        case .fourBlocks:
            return [SlotGrid.Area(columns: low, rows: low), SlotGrid.Area(columns: high, rows: low),
                    SlotGrid.Area(columns: low, rows: high), SlotGrid.Area(columns: high, rows: high)]
        }
    }

    var frames: [CGRect] { areas.map { $0.rect.insetBy(dx: -10, dy: -10) } }

    /// The preset a page's areas are, give or take a few pixels (older pages draw rows 4 px shorter), or nil.
    static func matching(_ current: [CGRect]) -> LayoutPreset? {
        allCases.first { preset in
            let frames = preset.frames
            return frames.count == current.count && zip(frames, current).allSatisfy { a, b in
                abs(a.minX - b.minX) <= 4 && abs(a.minY - b.minY) <= 4 && abs(a.maxX - b.maxX) <= 4 && abs(a.maxY - b.maxY) <= 4
            }
        }
    }
}
