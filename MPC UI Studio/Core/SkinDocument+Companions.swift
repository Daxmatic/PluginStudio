//
//  SkinDocument+Companions.swift
//  MPC UI Studio
//
//  Components made of several entries (a fader is a groove plus a slider, the combobox with slider is a
//  field, a groove and a slider, a radio group is one button per choice) are separate entries in the file.
//  This finds the entries that belong together, so selecting, deleting and swapping treat them as one.
//

import CoreGraphics
import Foundation

extension SkinDocument {

    /// The other top-level entries that belong to `node`: neighbours in the list that are either artwork
    /// (an unbound image) lying inside the group, or a control wired to the same parameter touching it.
    func companions(of node: SceneNode) -> [SceneNode] {
        guard node.depth == 0, let tab = currentTab else { return [] }
        let tops = tab.nodes.filter { $0.depth == 0 }
        guard let seed = tops.firstIndex(where: { $0.id == node.id }) else { return [] }
        var lo = seed, hi = seed
        var union = node.rect
        let handle = node.handle

        func joins(_ c: SceneNode) -> Bool {
            if c.type == "Image" && c.handle == nil { return union.insetBy(dx: -6, dy: -6).contains(c.rect) }
            // A caption on top of a switch segment: a Label on the component's own parameter, inside it. Skipping
            // these also cut off the tap buttons stored after them, so a swap left both behind on the page.
            if c.type == "Label" {
                guard let handle, c.handle == handle else { return false }
                return union.insetBy(dx: -2, dy: -2).contains(c.rect)
            }
            guard let h = c.handle, h == handle || tops[lo...hi].contains(where: { $0.handle == h }),
                  c.rect.intersects(union.insetBy(dx: -2, dy: -2)) else { return false }
            // The same kind of control only belongs when it sits beside the others (a radio group's buttons),
            // not on top of one (a duplicate).
            return !tops[lo...hi].contains { $0.type == c.type && $0.rect.intersects(c.rect.insetBy(dx: 3, dy: 3)) }
        }
        var grew = true
        while grew {
            grew = false
            if lo > 0, joins(tops[lo - 1]) { lo -= 1; union = union.union(tops[lo].rect); grew = true }
            if hi < tops.count - 1, joins(tops[hi + 1]) { hi += 1; union = union.union(tops[hi].rect); grew = true }
        }
        return tops[lo...hi].filter { $0.id != node.id }
    }

    /// The node, its companions and everything inside them (the rows a layers list shows beneath each).
    func family(of id: String) -> Set<String> {
        guard let tab = currentTab, let node = tab.nodes.first(where: { $0.id == id }) else { return [id] }
        var roots = [node]
        if node.depth == 0 { roots += companions(of: node) }
        var result: Set<String> = []
        for root in roots {
            guard let at = tab.nodes.firstIndex(where: { $0.id == root.id }) else { continue }
            result.insert(root.id)
            var next = at + 1
            while next < tab.nodes.count, tab.nodes[next].depth > root.depth { result.insert(tab.nodes[next].id); next += 1 }
        }
        return result
    }

    /// What swapping `node` takes away: its component (the top-level entry and its companions) plus every other
    /// selected top-level entry lying inside that component. What is selected on the canvas is what goes, so
    /// a part the grouping missed can be added to the selection by hand and is removed with the rest.
    func entriesReplaced(bySwapping node: SceneNode) -> [SceneNode] {
        guard let top = topLevelNode(of: node), let tab = currentTab else { return [] }
        let group = [top] + companions(of: top)
        let ids = Set(group.map(\.id))
        let chosen = Set(selectedNodes.compactMap { topLevelNode(of: $0)?.id })
        guard !ids.isDisjoint(with: chosen) else { return group }
        let area = group.reduce(top.rect) { $0.union($1.rect) }.insetBy(dx: -2, dy: -2)
        let extras = tab.nodes.filter { $0.depth == 0 && !ids.contains($0.id) && chosen.contains($0.id) && area.contains($0.rect) }
        return group + extras
    }

    /// `selection` after the user clicked in the layers list. A first click takes the whole component;
    /// clicking again on something already selected narrows the selection to just that.
    func selection(after new: Set<String>, from old: Set<String>) -> Set<String> {
        if new.count == 1, let only = new.first, old.contains(only), old.count > 1 { return new }
        var result = new
        for id in new.subtracting(old) { result.formUnion(family(of: id)) }
        for id in old.subtracting(new) { result.subtract(family(of: id)) }
        return result
    }

    /// Other top-level entries wired to `parameter`, for cleaning up duplicated mappings.
    func otherEntries(wiredTo parameter: Int, besides node: SceneNode) -> [SceneNode] {
        (currentTab?.nodes ?? []).filter { $0.depth == 0 && $0.id != node.id && wiredParameters(of: $0).contains(parameter) }
    }

    /// Remove every mapping of `node` that points at `parameter`.
    func unbind(_ node: SceneNode, parameter: Int) {
        let kept = remapPairs(of: node).filter { ParameterTable.parameterIndex(of: $0.value) != parameter }
        setRemap(node, pairs: kept)
    }

    /// The top-level entry a node belongs to: itself, or the component it sits inside.
    func topLevelNode(of node: SceneNode) -> SceneNode? {
        guard node.depth > 0 else { return node }
        guard let tab = currentTab, let at = tab.nodes.firstIndex(where: { $0.id == node.id }) else { return nil }
        return tab.nodes[..<at].last(where: { $0.depth == 0 })
    }

    /// The slot of the 4 x 4 grid whose centre is nearest `rect`'s centre.
    static func nearestSlot(to rect: CGRect) -> CGRect {
        let slots = QLinks.slotY.flatMap { y in QLinks.slotX.map { CGRect(x: $0, y: y, width: 278, height: 107) } }
        func distance(_ r: CGRect) -> CGFloat { hypot(r.midX - rect.midX, r.midY - rect.midY) }
        return slots.min { distance($0) < distance($1) } ?? CGRect(x: QLinks.slotX[0], y: QLinks.slotY[0], width: 278, height: 107)
    }
}


extension SkinDocument {
    /// The shared controls this app generates (combobox, knob and menu controls with an overlay).
    nonisolated static func isStudioControl(_ type: String) -> Bool {
        type.hasPrefix("studio combobox") || type.hasPrefix("studio menu control") || type.hasPrefix("studio knob control")
    }

    /// Controls made by earlier versions carry the handle "Invalid" on the control itself, which hides them on
    /// the MPC (and on the Studio canvas). Every control reads its parameter through "Data". Returns how many were repaired.
    @discardableResult
    func repairComboboxHandles() -> Int {
        guard isEditable else { return 0 }
        var paths: [JSONPath] = []
        for tab in tabs {
            for node in tab.nodes where node.depth == 0 && SkinDocument.isStudioControl(node.type) {
                if entry(at: node.path)?["componentData"]?["data"]?["handleName"]?.stringValue == "Invalid" { paths.append(node.path) }
            }
        }
        let legacyMenu = usesLegacyMenuOverlay
        guard !paths.isEmpty || legacyMenu else { return 0 }
        edit { tree in
            for path in paths {
                tree.setValue(.string("Data"), at: path + [.key("componentData"), .key("data"), .key("handleName")])
            }
            if legacyMenu { SkinDocument.moveToSDKMenuOverlay(&tree) }
        }
        return paths.count + (legacyMenu ? 1 : 0)
    }

    /// Opens the old "studio menu overlay", whose list stayed empty on the MPC.
    var usesLegacyMenuOverlay: Bool {
        SkinScene.localDefinitions(tui["pageData"] ?? .null)[ComponentLibrary.legacyMenuOverlayKey] != nil
    }

    /// Point every "Show Overlay" at the SDK's "menu overlay" instead of the studio one, add that overlay when the
    /// skin has none, and drop the studio one.
    nonisolated static func moveToSDKMenuOverlay(_ tree: inout JSON) {
        let old = ComponentLibrary.legacyMenuOverlayKey, new = ComponentLibrary.menuOverlayKey
        func repoint(_ json: JSON) -> JSON {
            switch json {
            case .array(let items): return .array(items.map(repoint))
            case .object(var object):
                if object.members.contains(where: { $0.key == "handler" && $0.value.stringValue == "Show Overlay" }),
                   let i = object.members.firstIndex(where: { $0.key == "additionalData" && $0.value.stringValue == old }) {
                    object.members[i].value = .string(new)
                }
                for i in object.members.indices { object.members[i].value = repoint(object.members[i].value) }
                return .object(object)
            default: return json
            }
        }
        tree = repoint(tree)
        let path: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")]
        guard var defs = tree.value(at: path)?.arrayValue else { return }
        let background = tree.value(at: [.key("pageData"), .key("tabs"), .index(0), .key("componentDefinition"),
                                         .key("backgroundData"), .key("unfocussed"), .key("colour")])?.stringValue
        defs.removeAll { $0["key"]?.stringValue == old }
        if !defs.contains(where: { $0["key"]?.stringValue == new }) {
            let colour = background.flatMap { $0.count == 8 ? "ff" + $0.suffix(6) : nil } ?? "ff000000"
            defs.append(ComponentLibrary.definitionPair(new, ComponentLibrary.overlayDefinition(menu: true, bipolar: false, background: colour)))
        }
        tree.setValue(.array(defs), at: path)
    }
}


extension SkinDocument {
    /// What kind of widget a type is, whatever style it came from: "crt knobUni" and "tr808 knobUni" are both "knobUni";
    /// the generated "studio combobox flat <theme>" is "studio combobox".
    nonisolated static func kindKey(of type: String) -> String {
        let words = type.split(separator: " ").map(String.init)
        if type.hasPrefix("studio ") { return words.prefix(2).joined(separator: " ") }
        return words.count > 1 ? words.dropFirst().joined(separator: " ") : type
    }

    /// The components among `nodes`, once each: a selected part stands for its whole component.
    func componentTops(of nodes: [SceneNode]) -> [SceneNode] {
        var seen = Set<String>()
        var result: [SceneNode] = []
        let tops = nodes.compactMap { topLevelNode(of: $0) }.sorted { lhs, rhs in
            (currentTab?.nodes.firstIndex { $0.id == lhs.id } ?? 0) < (currentTab?.nodes.firstIndex { $0.id == rhs.id } ?? 0)
        }
        for top in tops where !seen.contains(top.id) {
            seen.insert(top.id)
            seen.formUnion(companions(of: top).map(\.id))
            result.append(top)
        }
        return result
    }

    /// Every component on the page of the same kind as `node`.
    func componentsLike(_ node: SceneNode, sameTypeOnly: Bool = false) -> [SceneNode] {
        guard let top = topLevelNode(of: node) else { return [] }
        return components(ofType: top.type, sameTypeOnly: sameTypeOnly)
    }

    /// Every component on the current page of the same kind (or exact type) as `type`.
    func components(ofType type: String, sameTypeOnly: Bool = false) -> [SceneNode] {
        guard let tab = currentTab else { return [] }
        let kind = Self.kindKey(of: type)
        let like = tab.nodes.filter {
            $0.depth == 0 && !$0.isImported && (sameTypeOnly ? $0.type == type : Self.kindKey(of: $0.type) == kind)
        }
        return componentTops(of: like)
    }

    /// Select every component like `node` (with all their parts). Returns how many components were selected.
    @discardableResult
    func selectAllLike(_ node: SceneNode, sameTypeOnly: Bool = false) -> Int {
        let tops = componentsLike(node, sameTypeOnly: sameTypeOnly)
        selection = Set(tops.flatMap { top in [top.id] + companions(of: top).map(\.id) })
        return tops.count
    }
}
