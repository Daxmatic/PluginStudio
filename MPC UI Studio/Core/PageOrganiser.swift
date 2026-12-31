//
//  PageOrganiser.swift
//  MPC UI Studio
//
//  Organise by group: the components of a page sorted into groups (Osc 1, Filter, Env…), each group on its own
//  rows (or columns) of the 4 x 4 slot grid, so every Q-Link focus area holds one group. A group starts on a fresh
//  row; a group that doesn't fit what is left of a page goes to the next page, and one larger than a page fills
//  whole pages. The pages after the first are sub-pages of the same function key.
//
//  Groups are suggested from the parameter names: "Osc 1 Pitch" and "Osc 1 Wave" go in "Osc 1", "Filter Cutoff"
//  and "Filter Reso" in "Filter". Names that share nothing with another end up in "Other".
//

import CoreGraphics
import Foundation

nonisolated enum PageOrganiser {

    static let lanes = 4, laneLength = 4
    static let otherName = "Other"

    // MARK: Suggesting groups

    /// The group a parameter name suggests ("Osc 1 Pitch" → "Osc 1", "Filter Cutoff" → "Filter"), or nil for a name of one word.
    static func groupKey(for name: String) -> String? {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "_" || $0 == "-" || $0 == "." }).map(String.init)
        guard words.count >= 2 else { return nil }
        // "Osc 1", "Env 2", "LFO A": a number or a single letter after the first word is part of the group's name.
        if words.count >= 3, Int(words[1]) != nil || (words[1].count == 1 && words[1].first?.isLetter == true) {
            return words[0] + " " + words[1]
        }
        return words[0]
    }

    /// The group name of every item, in the order given: by the shared first word(s) of the names, groups of one
    /// item joining "Other". Group names keep the spelling they first appear with.
    static func suggestedGroups(for names: [String?]) -> [String] {
        let keys = names.map { $0.flatMap(groupKey) }
        var counts: [String: Int] = [:]
        var spelling: [String: String] = [:]
        for key in keys.compactMap({ $0 }) {
            counts[key.lowercased(), default: 0] += 1
            if spelling[key.lowercased()] == nil { spelling[key.lowercased()] = key }
        }
        return keys.map { key in
            guard let key, (counts[key.lowercased()] ?? 0) >= 2 else { return otherName }
            return spelling[key.lowercased()] ?? key
        }
    }

    // MARK: Placing

    /// One component to place: how many slots it takes across the lanes and along them.
    struct Unit: Equatable, Sendable {
        var laneSpan: Int
        var length: Int
    }

    struct Placement: Equatable, Sendable {
        /// 0 = the page being organised, 1 = the first page after it…
        var page: Int
        var lane: Int
        var position: Int
    }

    /// The lanes a group takes on one page.
    struct Band: Equatable, Sendable {
        var page: Int
        var group: Int
        var lanes: ClosedRange<Int>
    }

    struct Plan: Equatable, Sendable {
        /// Per unit, in the order given; nil for one too large for a page.
        var placements: [Placement?]
        var bands: [Band]
        var pageCount: Int { (bands.map(\.page).max() ?? 0) + 1 }
    }

    /// Place `groups` (each a list of indices into `units`, in order) on pages of 4 lanes of 4 slots.
    static func plan(units: [Unit], groups: [[Int]]) -> Plan {
        var placements = [Placement?](repeating: nil, count: units.count)
        var bands: [Band] = []
        var page = 0
        var nextLane = 0            // the first lane no group uses yet on `page`
        var taken = Set<Int>()      // lane * laneLength + position, on `page`

        func fits(_ unit: Unit, lane: Int, position: Int) -> Bool {
            guard lane + unit.laneSpan <= lanes, position + unit.length <= laneLength else { return false }
            for l in lane..<(lane + unit.laneSpan) { for p in position..<(position + unit.length) where taken.contains(l * laneLength + p) { return false } }
            return true
        }
        func take(_ unit: Unit, lane: Int, position: Int) {
            for l in lane..<(lane + unit.laneSpan) { for p in position..<(position + unit.length) { taken.insert(l * laneLength + p) } }
        }
        /// Lanes the members need when packed on their own, from lane 0 of an empty page (nil: more than a page).
        func lanesNeeded(_ members: [Int]) -> Int? {
            var trial = Set<Int>(), last = -1
            for index in members {
                let unit = units[index]
                var placed = false
                search: for lane in 0..<lanes { for position in 0..<laneLength {
                    guard lane + unit.laneSpan <= lanes, position + unit.length <= laneLength else { continue }
                    let cells = (lane..<(lane + unit.laneSpan)).flatMap { l in (position..<(position + unit.length)).map { l * laneLength + $0 } }
                    guard trial.isDisjoint(with: cells) else { continue }
                    trial.formUnion(cells); last = max(last, lane + unit.laneSpan - 1); placed = true
                    break search
                } }
                if !placed { return nil }
            }
            return last + 1
        }

        for (g, members) in groups.enumerated() where !members.isEmpty {
            // A group that fits on a page but not in what is left of this one starts the next page.
            if let needed = lanesNeeded(members), nextLane + needed > lanes, nextLane > 0 {
                page += 1; nextLane = 0; taken = []
            }
            var bandStart = nextLane, bandEnd = nextLane - 1
            for index in members {
                let unit = units[index]
                guard unit.laneSpan <= lanes, unit.length <= laneLength else { continue }
                var spot: (Int, Int)?
                search: for lane in bandStart..<lanes { for position in 0..<laneLength where fits(unit, lane: lane, position: position) {
                    spot = (lane, position); break search
                } }
                if spot == nil {
                    // This page is full: the group carries on at the top of the next one.
                    if bandEnd >= bandStart { bands.append(Band(page: page, group: g, lanes: bandStart...bandEnd)) }
                    page += 1; taken = []; bandStart = 0; bandEnd = -1
                    spot = (0, 0)
                }
                let (lane, position) = spot!
                take(unit, lane: lane, position: position)
                placements[index] = Placement(page: page, lane: lane, position: position)
                bandEnd = max(bandEnd, lane + unit.laneSpan - 1)
            }
            if bandEnd >= bandStart { bands.append(Band(page: page, group: g, lanes: bandStart...bandEnd)) }
            nextLane = bandEnd + 1
            if nextLane >= lanes { page += 1; nextLane = 0; taken = [] }
        }
        return Plan(placements: placements, bands: bands)
    }

    // MARK: Geometry

    /// The slot area of a placement, with lanes as rows or as columns.
    static func area(of placement: Placement, unit: Unit, rows: Bool) -> SlotGrid.Area {
        let lanes = placement.lane...(placement.lane + unit.laneSpan - 1)
        let along = placement.position...(placement.position + unit.length - 1)
        return rows ? SlotGrid.Area(columns: along, rows: lanes) : SlotGrid.Area(columns: lanes, rows: along)
    }

    /// A unit for a component covering `area`.
    static func unit(for area: SlotGrid.Area, rows: Bool) -> Unit {
        rows ? Unit(laneSpan: area.rows.count, length: area.columns.count) : Unit(laneSpan: area.columns.count, length: area.rows.count)
    }

    /// The focus frame around a band: its lanes, the full length of the grid, 10 px around the slots.
    static func frame(of band: Band, rows: Bool) -> CGRect {
        let all = 0...(laneLength - 1)
        let area = rows ? SlotGrid.Area(columns: all, rows: band.lanes) : SlotGrid.Area(columns: band.lanes, rows: all)
        return area.rect.insetBy(dx: -10, dy: -10)
    }
}
