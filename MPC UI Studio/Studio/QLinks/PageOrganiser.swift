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

    /// How twin groups (Osc A and Osc B) are placed.
    enum TwinMode: String, CaseIterable, Identifiable, Sendable {
        case nextPage, aligned, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .nextPage: "Same slots on the next page"
            case .aligned: "Next to each other, lined up"
            case .off: "Like any other group"
            }
        }
    }

    /// Place `groups` (each a list of indices into `units`, in order) on pages of 4 lanes of 4 slots.
    /// `twinOf` maps a twin group to the group it copies (Osc B → Osc A) and `partner` each of its units to the
    /// unit in that group with the same role (Osc B Pitch → Osc A Pitch), which it lines up with.
    static func plan(units: [Unit], groups: [[Int]], twinOf: [Int: Int] = [:], partner: [Int: Int] = [:],
                     mode: TwinMode = .off) -> Plan {
        var packer = Packer(units: units)
        let twins = mode == .off ? [:] : twinOf
        for (g, members) in groups.enumerated() where !members.isEmpty {
            if let primary = twins[g] {
                if mode == .aligned, let band = packer.onlyBand(of: primary) {
                    packer.placeAligned(members, group: g, like: band, partner: partner)
                    continue
                }
                if mode == .nextPage { continue }      // after every other group, below
            }
            packer.placeFlowing(members, group: g)
        }
        if mode == .nextPage {
            // Pages of twins follow the pages of the groups they copy: for every page with a group that has a twin,
            // one page per twin, in order. A twin of a group spread over several pages just flows on.
            let mainPages = packer.nextFreshPage
            var twinPage: [String: Int] = [:]      // "page/rank" → page
            var rank: [Int: Int] = [:]             // twin group → 1, 2… among the twins of its primary
            var seen: [Int: Int] = [:]
            for g in groups.indices.sorted() {
                guard let primary = twins[g] else { continue }
                seen[primary, default: 0] += 1
                rank[g] = seen[primary]
            }
            var nextPage = mainPages
            var deferred: [Int] = []
            for (g, members) in groups.enumerated() where !members.isEmpty {
                guard let primary = twins[g], let r = rank[g] else { continue }
                guard let band = packer.onlyBand(of: primary) else { deferred.append(g); continue }
                let key = "\(band.page)/\(r)"
                if twinPage[key] == nil { twinPage[key] = nextPage; nextPage += 1 }
                packer.placeMirrored(members, group: g, like: band, onPage: twinPage[key]!, partner: partner)
            }
            packer.startPage(nextPage)
            for g in deferred { packer.placeFlowing(groups[g], group: g) }
        }
        return Plan(placements: packer.placements, bands: packer.bands)
    }

    /// Words a twin differs in: the first single letter or digit word ("Osc A Pitch", "Env 2 Attack", "B Pitch 1": B,
    /// so that B Pitch 1 is the twin of A Pitch 1, not of B Pitch 2).
    /// Returns the name with that word blanked ("Osc • Pitch") and the word, or nil.
    static func twinKey(_ name: String) -> (base: String, mark: String)? {
        let words = name.split(separator: " ").map(String.init)
        guard words.count >= 2 else { return nil }
        for i in words.indices where words[i].count == 1 && (words[i].first?.isNumber == true || words[i].first?.isUppercase == true) {
            var base = words
            base[i] = "•"
            return (base.joined(separator: " ").lowercased(), words[i])
        }
        return nil
    }

    /// For named groups, in order: each twin group (Osc B) → the first group of its twin set (Osc A).
    static func twinGroups(_ names: [String]) -> [Int: Int] {
        var first: [String: Int] = [:]
        var result: [Int: Int] = [:]
        for (i, name) in names.enumerated() {
            guard let key = twinKey(name) else { continue }
            if let primary = first[key.base] { result[i] = primary } else { first[key.base] = i }
        }
        return result
    }

    /// For each unit of a twin group, the unit of its primary group whose name differs only by the twin's mark.
    static func partners(names: [String], groupOf: [Int], twinOf: [Int: Int]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        for (i, name) in names.enumerated() {
            guard let primary = twinOf[groupOf[i]], let key = twinKey(name) else { continue }
            if let match = names.indices.first(where: { groupOf[$0] == primary && twinKey(names[$0])?.base == key.base }) {
                result[i] = match
            }
        }
        return result
    }

    /// Fills pages lane by lane.
    private struct Packer {
        let units: [Unit]
        var placements: [Placement?]
        var bands: [Band] = []
        var taken: [Int: Set<Int>] = [:]     // page → lane * laneLength + position
        var page = 0
        var nextLane = 0                      // the first lane no group uses yet on `page`

        init(units: [Unit]) {
            self.units = units
            placements = Array(repeating: nil, count: units.count)
        }

        /// The first page nothing has been put on yet.
        var nextFreshPage: Int { max(page + (nextLane > 0 ? 1 : 0), (taken.keys.max() ?? -1) + 1) }

        mutating func startPage(_ p: Int) { page = p; nextLane = 0 }

        func cells(_ unit: Unit, lane: Int, position: Int) -> [Int] {
            (lane..<(lane + unit.laneSpan)).flatMap { l in (position..<(position + unit.length)).map { l * PageOrganiser.laneLength + $0 } }
        }

        func fits(_ unit: Unit, page: Int, lane: Int, position: Int) -> Bool {
            guard lane >= 0, position >= 0, lane + unit.laneSpan <= PageOrganiser.lanes,
                  position + unit.length <= PageOrganiser.laneLength else { return false }
            return taken[page, default: []].isDisjoint(with: cells(unit, lane: lane, position: position))
        }

        mutating func take(_ index: Int, page: Int, lane: Int, position: Int) {
            taken[page, default: []].formUnion(cells(units[index], lane: lane, position: position))
            placements[index] = Placement(page: page, lane: lane, position: position)
        }

        func firstFree(_ unit: Unit, page: Int, from lane: Int) -> (Int, Int)? {
            for l in lane..<PageOrganiser.lanes { for p in 0..<PageOrganiser.laneLength where fits(unit, page: page, lane: l, position: p) { return (l, p) } }
            return nil
        }

        /// The single band a group took, when it took one.
        func onlyBand(of group: Int) -> Band? {
            let mine = bands.filter { $0.group == group }
            return mine.count == 1 ? mine[0] : nil
        }

        /// Lanes `members` need packed on their own from lane 0 of an empty page; nil when more than a page.
        func lanesNeeded(_ members: [Int]) -> Int? {
            var trial = Packer(units: units)
            var last = -1
            for index in members {
                guard let (l, p) = trial.firstFree(units[index], page: 0, from: 0) else { return nil }
                trial.take(index, page: 0, lane: l, position: p)
                last = max(last, l + units[index].laneSpan - 1)
            }
            return last + 1
        }

        /// A group starting on a fresh lane, moving to the next page when it doesn't fit what is left of this one.
        mutating func placeFlowing(_ members: [Int], group g: Int) {
            if let needed = lanesNeeded(members), nextLane + needed > PageOrganiser.lanes, nextLane > 0 {
                page += 1; nextLane = 0
            }
            var bandStart = nextLane, bandEnd = nextLane - 1
            for index in members {
                let unit = units[index]
                guard unit.laneSpan <= PageOrganiser.lanes, unit.length <= PageOrganiser.laneLength else { continue }
                var spot = firstFree(unit, page: page, from: bandStart)
                if spot == nil {
                    // This page is full: the group carries on at the top of the next one.
                    if bandEnd >= bandStart { bands.append(Band(page: page, group: g, lanes: bandStart...bandEnd)) }
                    page += 1; bandStart = 0; bandEnd = -1
                    spot = firstFree(unit, page: page, from: 0)
                }
                guard let (lane, position) = spot else { continue }
                take(index, page: page, lane: lane, position: position)
                bandEnd = max(bandEnd, lane + unit.laneSpan - 1)
            }
            if bandEnd >= bandStart { bands.append(Band(page: page, group: g, lanes: bandStart...bandEnd)) }
            nextLane = bandEnd + 1
            if nextLane >= PageOrganiser.lanes { page += 1; nextLane = 0 }
        }

        /// A twin group on its own lanes in the flow, each unit at its partner's place within the band.
        mutating func placeAligned(_ members: [Int], group g: Int, like band: Band, partner: [Int: Int]) {
            let height = band.lanes.count
            if nextLane + height > PageOrganiser.lanes, nextLane > 0 { page += 1; nextLane = 0 }
            let shift = nextLane - band.lanes.lowerBound
            place(members, group: g, page: page, laneShift: shift, from: nextLane, partner: partner)
        }

        /// A twin group on page `target`, each unit in its partner's slot.
        mutating func placeMirrored(_ members: [Int], group g: Int, like band: Band, onPage target: Int, partner: [Int: Int]) {
            // The flow (page, nextLane) is not this page's: keep it as it was.
            let saved = (page, nextLane)
            place(members, group: g, page: target, laneShift: 0, from: band.lanes.lowerBound, partner: partner)
            (page, nextLane) = saved
        }

        /// Units with a placed partner go to the partner's lane (shifted) and position; the others to the first free
        /// slot from lane `from`. The band covers every lane used.
        private mutating func place(_ members: [Int], group g: Int, page p: Int, laneShift: Int, from: Int, partner: [Int: Int]) {
            var used: [Int] = []
            var rest: [Int] = []
            for index in members {
                if let other = partner[index], let at = placements[other],
                   fits(units[index], page: p, lane: at.lane + laneShift, position: at.position) {
                    take(index, page: p, lane: at.lane + laneShift, position: at.position)
                    used.append(at.lane + laneShift); used.append(at.lane + laneShift + units[index].laneSpan - 1)
                } else {
                    rest.append(index)
                }
            }
            for index in rest {
                guard let (l, pos) = firstFree(units[index], page: p, from: from) ?? firstFree(units[index], page: p, from: 0) else { continue }
                take(index, page: p, lane: l, position: pos)
                used.append(l); used.append(l + units[index].laneSpan - 1)
            }
            guard let low = used.min(), let high = used.max() else { return }
            bands.append(Band(page: p, group: g, lanes: low...high))
            if p == page {
                nextLane = max(nextLane, high + 1)
                if nextLane >= PageOrganiser.lanes { page += 1; nextLane = 0 }
            }
        }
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
