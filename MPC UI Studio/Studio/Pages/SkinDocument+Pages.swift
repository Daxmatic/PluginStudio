//
//  SkinDocument+Pages.swift
//  MPC UI Studio
//
//  Pages and sub-pages. A page sits on a function key under the screen (fnKeyIndex); when several
//  pages share a key, the later ones are sub-pages reached by pressing that key again (fnKeySubIndex).
//  Q-Links.json is keyed the same way (Tab and SubTab, 1-based), so every change here moves the Q-Link
//  assignments together with their page, in one undo step.
//

import Foundation

nonisolated struct TabKey: Hashable, Comparable, Sendable {
    let fn: Int
    let sub: Int

    static let maxFunctionKeys = 8
    static let maxSubTabs = 8
    static let maxTabs = 32

    static func < (a: TabKey, b: TabKey) -> Bool { a.fn != b.fn ? a.fn < b.fn : a.sub < b.sub }
}

/// The pages on one function key; the first is the key's main page.
struct PageGroup: Identifiable {
    var fn: Int
    var pages: [SkinTab]
    var id: Int { fn }
}

extension SkinDocument {

    static let tabsPath: JSONPath = [.key("pageData"), .key("tabs")]
    private static let qMapPath: JSONPath = [.key("Screen Mode Q-Links"), .key("map")]

    func key(of tab: SkinTab) -> TabKey { TabKey(fn: tab.fnKeyIndex, sub: tab.fnKeySubIndex) }

    var tabKeys: [TabKey] { tabs.map(key(of:)) }

    /// Pages grouped by function key, in key order.
    var pageGroups: [PageGroup] {
        Dictionary(grouping: tabs, by: \.fnKeyIndex).keys.sorted().map { fn in
            PageGroup(fn: fn, pages: tabs.filter { $0.fnKeyIndex == fn }.sorted { $0.fnKeySubIndex < $1.fnKeySubIndex })
        }
    }

    /// "F4" for a main page, "F4.2" for its first sub-page.
    func keyLabel(of tab: SkinTab) -> String {
        tab.fnKeySubIndex == 0 ? "F\(tab.fnKeyIndex + 1)" : "F\(tab.fnKeyIndex + 1).\(tab.fnKeySubIndex + 1)"
    }

    var canAddPage: Bool { isEditable && tabs.count < TabKey.maxTabs }

    func canAddSubPage(toFunctionKey fn: Int) -> Bool {
        canAddPage && tabKeys.filter { $0.fn == fn }.count < TabKey.maxSubTabs
    }

    // MARK: Adding

    /// A new page under function key `fn`, after its existing pages.
    func addSubPage(toFunctionKey fn: Int, named name: String) {
        guard canAddSubPage(toFunctionKey: fn),
              var template = SkinTemplates.blankTUI(tabName: name, background: tabs.first?.backgroundColour ?? "ff1e1d1e")["pageData"]?["tabs"]?[0]
        else { return }
        let sub = (tabKeys.filter { $0.fn == fn }.map(\.sub).max() ?? -1) + 1
        template.setValue(.int(fn), at: [.key("fnKeyIndex")])
        template.setValue(.int(sub), at: [.key("fnKeySubIndex")])
        let key = TabKey(fn: fn, sub: sub)
        edit { tree in
            guard var list = tree.value(at: Self.tabsPath)?.arrayValue else { return }
            list.append(template)
            tree.setValue(.array(Self.sorted(list)), at: Self.tabsPath)
        }
        if let i = tabKeys.firstIndex(of: key) { currentTabIndex = i }
        selection = []
    }

    // MARK: Deleting

    /// Any page can go except the last one.
    func canDeletePage(_ tab: SkinTab) -> Bool { isEditable && tabs.count > 1 && tabs.contains { $0.index == tab.index } }

    /// Delete page `tab` and its Q-Link map, as one undo step. The pages after it close the gap: a main page's
    /// first sub-page becomes the main page, and later function keys move up one when a key is left empty.
    func deletePage(_ tab: SkinTab) {
        guard canDeletePage(tab) else { return }
        let gone = key(of: tab)
        let remaining = tabKeys.filter { $0 != gone }
        let map = Self.closingGaps(remaining)
        let selected = currentTab.map(key(of:))

        edit({ tree in
            guard var list = tree.value(at: Self.tabsPath)?.arrayValue else { return }
            list.removeAll { Self.keyOf($0) == gone }
            for i in list.indices {
                if let n = map[Self.keyOf(list[i])] {
                    list[i].setValue(.int(n.fn), at: [.key("fnKeyIndex")])
                    list[i].setValue(.int(n.sub), at: [.key("fnKeySubIndex")])
                }
            }
            tree.setValue(.array(Self.sorted(list)), at: Self.tabsPath)
        }, qlinks: qlinks == nil ? nil : { q in
            guard var entries = q.value(at: Self.qMapPath)?.arrayValue else { return }
            func k(_ e: JSON) -> TabKey { TabKey(fn: (e["Tab"]?.intValue ?? 1) - 1, sub: (e["SubTab"]?.intValue ?? 1) - 1) }
            entries.removeAll { k($0) == gone }
            for i in entries.indices {
                if let n = map[k(entries[i])] {
                    entries[i].setValue(.int(n.fn + 1), at: [.key("Tab")])
                    entries[i].setValue(.int(n.sub + 1), at: [.key("SubTab")])
                }
            }
            q.setValue(.array(entries), at: Self.qMapPath)
        })

        // Stay on the page that was selected; when that was the deleted one, go to the page before it.
        if let selected, selected != gone, let i = tabKeys.firstIndex(of: map[selected] ?? selected) {
            currentTabIndex = i
        } else {
            currentTabIndex = max(0, min(tab.index - 1, tabs.count - 1))
        }
        selection = []
    }

    // MARK: Moving

    /// The pages that travel with page `tab`: a main page takes its sub-pages along, a sub-page goes alone.
    private func travellers(of tab: SkinTab) -> [TabKey] {
        tab.fnKeySubIndex == 0 ? tabKeys.filter { $0.fn == tab.fnKeyIndex }.sorted() : [key(of: tab)]
    }

    /// Whether `tab` can become a sub-page of function key `fn`.
    func canMove(_ tab: SkinTab, underFunctionKey fn: Int) -> Bool {
        guard isEditable, tab.fnKeyIndex != fn else { return false }
        let there = tabKeys.filter { $0.fn == fn }.count
        return there > 0 && there + travellers(of: tab).count <= TabKey.maxSubTabs
    }

    /// Make `tab` (with its own sub-pages) sub-pages of function key `fn`, after the ones already there.
    /// Gaps this leaves are closed, so the pages after it move up a key.
    func move(_ tab: SkinTab, underFunctionKey fn: Int) {
        guard canMove(tab, underFunctionKey: fn) else { return }
        let start = (tabKeys.filter { $0.fn == fn }.map(\.sub).max() ?? -1) + 1
        var map: [TabKey: TabKey] = [:]
        for (n, k) in travellers(of: tab).enumerated() { map[k] = TabKey(fn: fn, sub: start + n) }
        remapKeys(map, closeGaps: true)
    }

    func canMakeMainPage(_ tab: SkinTab) -> Bool {
        isEditable && tab.fnKeySubIndex > 0 && Set(tabKeys.map(\.fn)).count < TabKey.maxFunctionKeys
    }

    /// Lift a sub-page onto the first free function key.
    func makeMainPage(_ tab: SkinTab) {
        guard canMakeMainPage(tab) else { return }
        let used = Set(tabKeys.map(\.fn))
        guard let free = (0..<TabKey.maxFunctionKeys).first(where: { !used.contains($0) }) else { return }
        remapKeys([key(of: tab): TabKey(fn: free, sub: 0)], closeGaps: true)
    }

    /// Swap a page with the one before (-1) or after (+1) it: a main page trades places with the
    /// neighbouring function key and its sub-pages, a sub-page with its neighbour on the same key.
    func movePage(_ tab: SkinTab, by delta: Int) {
        guard isEditable else { return }
        let k = key(of: tab)
        if k.sub == 0 {
            let fns = Set(tabKeys.map(\.fn)).sorted()
            guard let at = fns.firstIndex(of: k.fn), fns.indices.contains(at + delta) else { return }
            let other = fns[at + delta]
            var map: [TabKey: TabKey] = [:]
            for t in tabKeys {
                if t.fn == k.fn { map[t] = TabKey(fn: other, sub: t.sub) }
                else if t.fn == other { map[t] = TabKey(fn: k.fn, sub: t.sub) }
            }
            remapKeys(map, closeGaps: false)
        } else {
            let subs = tabKeys.filter { $0.fn == k.fn }.map(\.sub).sorted()
            guard let at = subs.firstIndex(of: k.sub), subs.indices.contains(at + delta) else { return }
            let n = TabKey(fn: k.fn, sub: subs[at + delta])
            remapKeys([k: n, n: k], closeGaps: false)
        }
    }

    func canMovePage(_ tab: SkinTab, by delta: Int) -> Bool {
        let k = key(of: tab)
        let siblings = k.sub == 0 ? Set(tabKeys.map(\.fn)).sorted() : tabKeys.filter { $0.fn == k.fn }.map(\.sub).sorted()
        guard let at = siblings.firstIndex(of: k.sub == 0 ? k.fn : k.sub) else { return false }
        return isEditable && siblings.indices.contains(at + delta)
    }

    // MARK: Plumbing

    private static func keyOf(_ tab: JSON) -> TabKey {
        TabKey(fn: tab["fnKeyIndex"]?.intValue ?? 0, sub: tab["fnKeySubIndex"]?.intValue ?? 0)
    }

    /// Stable sort of the tab list by function key and sub-tab.
    static func sorted(_ list: [JSON]) -> [JSON] {
        list.enumerated().sorted { a, b in
            let ka = keyOf(a.element), kb = keyOf(b.element)
            return ka != kb ? ka < kb : a.offset < b.offset
        }.map(\.element)
    }

    /// The renumbering that leaves no holes among function keys and sub-tabs.
    static func closingGaps(_ keys: [TabKey]) -> [TabKey: TabKey] {
        var map: [TabKey: TabKey] = [:]
        for (nf, fn) in Set(keys.map(\.fn)).sorted().enumerated() {
            for (ns, sub) in Set(keys.filter { $0.fn == fn }.map(\.sub)).sorted().enumerated() {
                let from = TabKey(fn: fn, sub: sub), to = TabKey(fn: nf, sub: ns)
                if from != to { map[from] = to }
            }
        }
        return map
    }

    /// Rename keys everywhere at once (so swaps work), in the skin and in Q-Links.json, as one undo step,
    /// and keep the same page selected.
    private func remapKeys(_ requested: [TabKey: TabKey], closeGaps: Bool) {
        let before = tabKeys
        var map = requested
        if closeGaps {
            let moved = before.map { requested[$0] ?? $0 }
            let closing = Self.closingGaps(moved)
            for k in before { map[k] = closing[requested[k] ?? k] ?? requested[k] ?? k }
        }
        map = map.filter { $0.key != $0.value }
        guard !map.isEmpty else { return }
        let selected = currentTab.map(key(of:))

        edit({ tree in
            guard var list = tree.value(at: Self.tabsPath)?.arrayValue else { return }
            for i in list.indices {
                if let n = map[Self.keyOf(list[i])] {
                    list[i].setValue(.int(n.fn), at: [.key("fnKeyIndex")])
                    list[i].setValue(.int(n.sub), at: [.key("fnKeySubIndex")])
                }
            }
            tree.setValue(.array(Self.sorted(list)), at: Self.tabsPath)
        }, qlinks: qlinks == nil ? nil : { q in
            guard var entries = q.value(at: Self.qMapPath)?.arrayValue else { return }
            for i in entries.indices {
                let k = TabKey(fn: (entries[i]["Tab"]?.intValue ?? 1) - 1, sub: (entries[i]["SubTab"]?.intValue ?? 1) - 1)
                if let n = map[k] {
                    entries[i].setValue(.int(n.fn + 1), at: [.key("Tab")])
                    entries[i].setValue(.int(n.sub + 1), at: [.key("SubTab")])
                }
            }
            entries = entries.enumerated().sorted { a, b in
                func k(_ e: JSON) -> TabKey { TabKey(fn: (e["Tab"]?.intValue ?? 1) - 1, sub: (e["SubTab"]?.intValue ?? 1) - 1) }
                return k(a.element) != k(b.element) ? k(a.element) < k(b.element) : a.offset < b.offset
            }.map(\.element)
            q.setValue(.array(entries), at: Self.qMapPath)
        })

        if let selected, let i = tabKeys.firstIndex(of: map[selected] ?? selected) { currentTabIndex = i }
        selection = []
    }
}
