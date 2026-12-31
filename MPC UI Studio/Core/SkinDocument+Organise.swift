//
//  SkinDocument+Organise.swift
//  MPC UI Studio
//
//  Organise by group on a page: its components gathered into groups, each on its own rows (or columns) with a
//  Q-Link focus area around it, and the groups that don't fit on following sub-pages (see PageOrganiser). The page,
//  the sub-pages and their Q-Links change together, as one undo step.
//

import CoreGraphics
import Foundation

/// One component on the page being organised: its page-level entries, where it sits and the group it goes in.
struct OrganiseItem: Identifiable, Equatable {
    var id: String
    var name: String
    var parameter: Int?
    var area: SlotGrid.Area
    var entryIndices: [Int]
    var group: String
}

extension SkinDocument {

    enum OrganiseOutcome: Equatable {
        case organised(groups: Int, pages: Int, newPages: Int)
        case refused(String)
    }

    /// Why the current page can't be organised, or nil when it can.
    var organiseBlocker: String? {
        guard isEditable, let tab = currentTab else { return "This skin can't be edited" }
        guard file == .touch else { return "Organising by group is for the touch screen pages" }
        if tabs.contains(where: { $0.index != tab.index && $0.rootPath == tab.rootPath }) {
            return "This page shares its components with another page"
        }
        return nil
    }

    /// The components of the current page on the slot grid, in reading order, each with a suggested group.
    /// Things overlapping each other (a bank's buttons, a knob and its caption) are one component.
    func organiseItems() -> [OrganiseItem] {
        guard let tab = currentTab else { return [] }
        let bound = tab.nodes.filter { $0.depth == 0 && $0.handle != nil && SlotGrid.applies(to: $0) && !$0.isGroupOutline }
        var units: [[SceneNode]] = componentTops(of: bound).map { [$0] + companions(of: $0) }
        // Merge components that overlap.
        var merged = true
        while merged {
            merged = false
            outer: for i in units.indices { for j in units.indices where j > i {
                let a = unionRect(units[i]), b = unionRect(units[j])
                let overlap = a.intersection(b)
                guard !overlap.isNull, overlap.width * overlap.height > 0.05 * min(a.width * a.height, b.width * b.height) else { continue }
                units[i] += units[j]; units.remove(at: j); merged = true
                break outer
            } }
        }
        var claimed = Set<Int>()
        var items: [OrganiseItem] = []
        for unit in units {
            let indices = unit.compactMap { node -> Int? in
                guard node.boundsKind == "Absolute", case .index(let i)? = node.path.last, claimed.insert(i).inserted else { return nil }
                return i
            }
            guard !indices.isEmpty, let area = SlotGrid.area(for: unionRect(unit)) else { continue }
            let parameter = unit.lazy.compactMap { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) }.first
            let name = parameter.flatMap { params.parameter(at: $0)?.name } ?? unit[0].name
            items.append(OrganiseItem(id: unit[0].id, name: name, parameter: parameter, area: area, entryIndices: indices.sorted(), group: ""))
        }
        items.sort { ($0.area.rows.lowerBound, $0.area.columns.lowerBound) < ($1.area.rows.lowerBound, $1.area.columns.lowerBound) }
        let groups = PageOrganiser.suggestedGroups(for: items.map(\.name))
        for i in items.indices { items[i].group = groups[i] }
        return items
    }

    private func unionRect(_ nodes: [SceneNode]) -> CGRect { nodes.dropFirst().reduce(nodes[0].rect) { $0.union($1.rect) } }

    /// What organising `items` in `groupOrder` would do, without doing it.
    func organisePlan(_ items: [OrganiseItem], groupOrder: [String], rows: Bool,
                      twins: PageOrganiser.TwinMode = .off) -> PageOrganiser.Plan {
        let units = items.map { PageOrganiser.unit(for: $0.area, rows: rows) }
        let groups = groupOrder.map { name in items.indices.filter { items[$0].group == name } }
        let twinOf = PageOrganiser.twinGroups(groupOrder)
        let groupOf = items.map { groupOrder.firstIndex(of: $0.group) ?? -1 }
        let partner = PageOrganiser.partners(names: items.map(\.name), groupOf: groupOf, twinOf: twinOf)
        return PageOrganiser.plan(units: units, groups: groups, twinOf: twinOf, partner: partner, mode: twins)
    }

    /// The sub-pages of the current page's function key after it with nothing on the slot grid: used before new ones.
    private func emptyPagesAfterCurrent() -> [SkinTab] {
        guard let tab = currentTab else { return [] }
        return tabs.filter { $0.fnKeyIndex == tab.fnKeyIndex && $0.fnKeySubIndex > tab.fnKeySubIndex }
            .sorted { $0.fnKeySubIndex < $1.fnKeySubIndex }
            .filter { page in !page.nodes.contains { SlotGrid.applies(to: $0) && !$0.isGroupOutline && SlotGrid.area(for: $0.rect) != nil } }
    }

    @discardableResult
    func organise(_ items: [OrganiseItem], groupOrder: [String], rows: Bool,
                  twins: PageOrganiser.TwinMode = .off) -> OrganiseOutcome {
        if let organiseBlocker { return .refused(organiseBlocker) }
        guard let source = currentTab, !items.isEmpty else { return .refused("There is nothing on the slot grid to organise") }
        let plan = organisePlan(items, groupOrder: groupOrder, rows: rows, twins: twins)
        if let index = plan.placements.firstIndex(where: { $0 == nil }) {
            return .refused("\(items[index].name) found no free slot: try fewer twins or another order")
        }

        // Page 0 is this page; then empty sub-pages of the same key; then new sub-pages.
        let reused = Array(emptyPagesAfterCurrent().prefix(plan.pageCount - 1))
        let newCount = plan.pageCount - 1 - reused.count
        let usedSubs = Set(tabs.filter { $0.fnKeyIndex == source.fnKeyIndex }.map(\.fnKeySubIndex))
        if newCount > 0 {
            guard usedSubs.count + newCount <= TabKey.maxSubTabs, tabs.count + newCount <= TabKey.maxTabs else {
                return .refused("The groups need \(newCount) more sub-page\(newCount == 1 ? "" : "s") than \(keyLabel(of: source)) has room for")
            }
        }
        var nextSub = (usedSubs.max() ?? 0) + 1
        var keys: [TabKey] = [key(of: source)] + reused.map { key(of: $0) }
        for _ in 0..<newCount { keys.append(TabKey(fn: source.fnKeyIndex, sub: nextSub)); nextSub += 1 }

        // Every entry's new bounds, and which page it goes to.
        var moves: [Int: (page: Int, offset: CGSize)] = [:]
        var links: [[Int]] = Array(repeating: Array(repeating: -1, count: 16), count: plan.pageCount)
        for (i, item) in items.enumerated() {
            guard let placement = plan.placements[i] else { continue }
            let target = PageOrganiser.area(of: placement, unit: PageOrganiser.unit(for: item.area, rows: rows), rows: rows).rect
            let offset = CGSize(width: target.minX - item.area.rect.minX, height: target.minY - item.area.rect.minY)
            for index in item.entryIndices { moves[index] = (placement.page, offset) }
            if let parameter = item.parameter, let link = QLinks.link(at: CGPoint(x: target.midX, y: target.midY)) {
                links[placement.page][link - 1] = parameter
            }
        }
        let frames: [[JSON]] = (0..<plan.pageCount).map { page in
            plan.bands.filter { $0.page == page }.map { .string(RectString.format(PageOrganiser.frame(of: $0, rows: rows))) }
        }
        let wasRows = qlinkDirection(for: source)?.isRows
        let direction: BankDirection = rows ? (wasRows == true ? qlinkDirection(for: source)! : .rowTopDown)
                                            : (wasRows == false ? qlinkDirection(for: source)! : .column)
        let background = source.backgroundColour ?? "ff1e1d1e"
        let sourceList = source.rootPath + [.key("componentsData")]

        edit({ tree in
            guard let list = tree.value(at: sourceList)?.arrayValue else { return }
            var kept: [JSON] = []
            var outgoing: [[JSON]] = Array(repeating: [], count: plan.pageCount)
            for (index, var entry) in list.enumerated() {
                guard let move = moves[index] else { kept.append(entry); continue }
                let boundsPath: JSONPath = [.key("bounds"), .key("bounds")]
                if let text = entry.value(at: boundsPath)?.stringValue, var r = RectString.parse(text) {
                    r.origin.x += move.offset.width
                    r.origin.y += move.offset.height
                    entry.setValue(.string(RectString.format(r)), at: boundsPath)
                }
                if move.page == 0 { kept.append(entry) } else { outgoing[move.page].append(entry) }
            }
            tree.setValue(.array(kept), at: sourceList)
            tree.setValue(.array(frames[0]), at: source.tabPath + [.key("qlinkBoundsData")])
            for (n, page) in reused.enumerated() {
                let path = page.rootPath + [.key("componentsData")]
                tree.setValue(.array((tree.value(at: path)?.arrayValue ?? []) + outgoing[n + 1]), at: path)
                tree.setValue(.array(frames[n + 1]), at: page.tabPath + [.key("qlinkBoundsData")])
            }
            guard newCount > 0, var tabList = tree.value(at: Self.tabsPath)?.arrayValue else { return }
            for n in 0..<newCount {
                let page = 1 + reused.count + n
                guard var template = SkinTemplates.blankTUI(tabName: "\(source.name) \(page + 1)", background: background)["pageData"]?["tabs"]?[0]
                else { continue }
                template.setValue(.int(keys[page].fn), at: [.key("fnKeyIndex")])
                template.setValue(.int(keys[page].sub), at: [.key("fnKeySubIndex")])
                template.setValue(.array(outgoing[page]), at: [.key("componentDefinition"), .key("componentsData")])
                template.setValue(.array(frames[page]), at: [.key("qlinkBoundsData")])
                tabList.append(template)
            }
            tree.setValue(.array(Self.sorted(tabList)), at: Self.tabsPath)
        }, qlinks: { q in
            let mapPath: JSONPath = [.key("Screen Mode Q-Links"), .key("map")]
            var map = q.value(at: mapPath)?.arrayValue ?? []
            for (page, key) in keys.enumerated() {
                let entry = JSON.object(JSONObject(pairs: [
                    ("Tab", .int(key.fn + 1)), ("SubTab", .int(key.sub + 1)), ("Bank Direction", .string(direction.rawValue)),
                    ("Q-Links", .object(JSONObject(pairs: (1...16).map { ("Q-Link \($0)", JSON.int(links[page][$0 - 1])) })))
                ]))
                if let i = map.firstIndex(where: { $0["Tab"]?.intValue == key.fn + 1 && $0["SubTab"]?.intValue == key.sub + 1 }) {
                    map[i] = entry
                } else {
                    map.append(entry)
                }
            }
            q.setValue(.array(map), at: mapPath)
        })
        selection = []
        return .organised(groups: Set(items.map(\.group)).count, pages: plan.pageCount, newPages: newCount)
    }
}
