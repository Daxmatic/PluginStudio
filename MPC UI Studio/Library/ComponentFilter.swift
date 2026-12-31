//
//  ComponentFilter.swift
//  MPC UI Studio
//
//  What My Components shows: pick a kind (Knobs, Faders…), a style (the name before " - ": Aurora, SDK Cyan…),
//  or type a search, and the matching components appear at once, under a heading per style or kind. With
//  nothing chosen the list is folded away, so the panel opens short.
//

import Foundation

nonisolated struct ComponentFilter: Equatable {
    var kind: String?
    var style: String?
    var query = ""

    /// The style of a saved component: the part of its name before the last " - ", or "Other".
    static func style(of component: SavedComponent) -> String {
        component.name.components(separatedBy: " - ").dropLast().first ?? "Other"
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    /// True when something is chosen or typed, so there is a list to show.
    var isActive: Bool { kind != nil || style != nil || !trimmedQuery.isEmpty }

    private func matchesQuery(_ component: SavedComponent) -> Bool {
        let text = trimmedQuery
        return text.isEmpty || component.name.localizedCaseInsensitiveContains(text)
            || component.source.localizedCaseInsensitiveContains(text)
    }

    /// The kinds, in the store's order, with how many components each has under the chosen style and search.
    func kinds(in groups: [(kind: String, items: [SavedComponent])]) -> [(name: String, count: Int)] {
        groups.map { group in
            (group.kind, group.items.filter { (style == nil || Self.style(of: $0) == style) && matchesQuery($0) }.count)
        }
        .filter { $0.count > 0 || $0.name == kind }
    }

    /// The styles, alphabetically, with how many components each has under the chosen kind and search.
    func styles(in groups: [(kind: String, items: [SavedComponent])]) -> [(name: String, count: Int)] {
        let items = groups.filter { kind == nil || $0.kind == kind }.flatMap(\.items).filter(matchesQuery)
        var counts = Dictionary(grouping: items, by: Self.style(of:)).mapValues(\.count)
        if let style, counts[style] == nil { counts[style] = 0 }
        return counts.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { ($0, counts[$0] ?? 0) }
    }

    /// The matching components under headings: by style when a kind is chosen, else by kind. Empty while nothing is
    /// chosen, unless `everythingWhenInactive` (the browser window, which has room for all of them).
    func sections(in groups: [(kind: String, items: [SavedComponent])],
                  everythingWhenInactive: Bool = false) -> [(heading: String, items: [SavedComponent])] {
        guard isActive || everythingWhenInactive else { return [] }
        let matching = groups.map { group in
            (kind: group.kind, items: group.items.filter { (kind == nil || group.kind == kind)
                && (style == nil || Self.style(of: $0) == style) && matchesQuery($0) })
        }
        .filter { !$0.items.isEmpty }
        if kind != nil, style == nil {
            let items = matching.flatMap(\.items)
            let byStyle = Dictionary(grouping: items, by: Self.style(of:))
            return byStyle.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { ($0, byStyle[$0] ?? []) }
        }
        return matching.map { ($0.kind, $0.items) }
    }
}
