//
//  AppModel+Fitting.swift
//  MPC UI Studio
//
//  Scaling widgets and fitting components into their Q-Link slots.
//

import AppKit
import Foundation

extension AppModel {

    /// Fit the selected component (the first selected widget's group) to its slot.
    func fitSelectionToSlot() {
        guard let skin, let id = skin.selection.sorted().first, let node = skin.node(id: id) else { return }
        fitGroupToSlot(containing: node)
    }

    /// Whether a widget's artwork can be rescaled: a top-level, fixed-position widget that does not
    /// use a shared definition.
    func canScale(_ node: SceneNode) -> Bool {
        node.depth == 0 && node.boundsKind == "Absolute" && !node.isContainer && !node.isImported
            && SkinScene.builtInTypes.contains(node.type)
    }

    /// Rescale a widget and its artwork to fit `target`, never leaving `container` (its Q-Link row).
    /// The widget keeps its parameter binding, actions and order; the old artwork files stay on disk
    /// because other widgets may use them.
    func scale(_ node: SceneNode, toFit target: CGRect, within container: CGRect?) {
        guard let skin, skin.isEditable, canScale(node), let entry = skin.entry(at: node.path) else { return }
        var assets: [String: Data] = [:]
        for path in ComponentCapture.imagePaths(in: entry) {
            if let data = try? Data(contentsOf: skin.folder.appending(path: path)) { assets[path] = data }
        }
        let current = GeneratedComponent(assets: assets, entries: [entry], bounds: node.rect)
        let scaled = ComponentScaling.fitted(current, into: target, within: container)
        do {
            try AssetWriter.write(scaled.assets, into: skin.folder)
            images.invalidate()
            skin.addComponent(scaled, replacingEntries: [node])     // only this widget; its companions stay
            statusMessage = "Scaled “\(node.name)” to \(Int(scaled.bounds.width)) × \(Int(scaled.bounds.height))"
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
        }
    }

    /// Scale several widgets together about the centre of the group: positions and sizes grow by
    /// `factor`, artwork is redrawn, and bindings stay. Inside a Q-Link row the group stays inside it.
    /// Widgets that cannot be rescaled (shared components, proportional bounds) are only moved.
    /// One undo step. Returns how many widgets were rescaled.
    @discardableResult
    func scaleGroup(_ nodes: [SceneNode], by requested: CGFloat) -> Int {
        guard let skin, skin.isEditable, let tab = skin.currentTab, nodes.count > 1 else { return 0 }
        let union = nodes.map(\.rect).reduce(nodes[0].rect) { $0.union($1) }
        let rows = Set(nodes.compactMap { tab.row(containing: $0.rect) })
        let container = rows.count == 1 && nodes.allSatisfy({ tab.row(containing: $0.rect) != nil }) ? rows.first : nil
        let plan = ComponentScaling.groupPlan(union: union, requested: requested, container: container)

        var replacements: [(path: JSONPath, entry: JSON)] = []
        var assets: [String: Data] = [:]
        var moveOnly: [(id: String, rect: CGRect)] = []
        for node in nodes {
            let target = ComponentScaling.transform(node.rect, in: union, plan: plan)
            guard canScale(node), let entry = skin.entry(at: node.path) else {
                // Same size, moved with the group.
                moveOnly.append((node.id, CGRect(origin: CGPoint(x: target.midX - node.rect.width / 2, y: target.midY - node.rect.height / 2), size: node.rect.size)))
                continue
            }
            var own: [String: Data] = [:]
            for path in ComponentCapture.imagePaths(in: entry) {
                if let data = try? Data(contentsOf: skin.folder.appending(path: path)) { own[path] = data }
            }
            let scaled = ComponentScaling.scaled(GeneratedComponent(assets: own, entries: [entry], bounds: node.rect),
                                                 by: plan.factor, centredOn: CGPoint(x: target.midX, y: target.midY),
                                                 resampleArtwork: plan.factor != 1)
            assets.merge(scaled.assets) { current, _ in current }
            if let scaledEntry = scaled.entries.first { replacements.append((node.path, scaledEntry)) }
        }
        do {
            try AssetWriter.write(assets, into: skin.folder)
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
            return 0
        }
        images.invalidate()
        skin.beginGesture()
        skin.replaceEntries(replacements)
        for item in moveOnly where skin.node(id: item.id).map(skin.canMove) == true { skin.setRect(id: item.id, to: item.rect) }
        skin.endGesture()
        statusMessage = "Scaled \(replacements.count) widgets to \(Int((plan.factor * 100).rounded())) %"
        return replacements.count
    }

    /// Fit a whole component (its entries together) into its slot area (the slot, or the block of slots it
    /// covers): shrunk evenly when it is larger, then centred there, or with `centre` false only moved as far as
    /// needed to lie inside. Anything that cannot be rescaled (shared components) is only moved.
    func fitGroupToSlot(containing node: SceneNode, quiet: Bool = false, centre: Bool = true) {
        guard let skin, skin.isEditable, let top = skin.topLevelNode(of: node) else { return }
        let members = [top] + skin.companions(of: top)
        let union = members.map(\.rect).reduce(top.rect) { $0.union($1) }
        let slot = SlotGrid.limit(for: union, groups: skin.currentTab?.qlinkBounds ?? []) ?? SkinDocument.nearestSlot(to: union)
        let factor = min(1, slot.width / union.width, slot.height / union.height)
        var scaledNote = ""
        let mark = skin.undoMark
        defer { skin.collapseUndo(since: mark) }
        if factor < 0.999 {
            if members.count == 1, top.isContainer, !top.isImported,
               let result = resizeSharedComponent(top, to: CGSize(width: min(union.width, slot.width), height: min(union.height, slot.height))) {
                // A shared component: its definition is resized, and every use of it with it.
                scaledNote = (result.uses > 1 ? ", with all \(result.uses) uses of “\(top.type)”" : ", resized")
                    + Self.problemNote(result.problems)
            } else if members.count > 1, members.allSatisfy(canScale) {
                scaleGroup(members, by: factor)
                scaledNote = ", scaled to \(Int((factor * 100).rounded())) %"
            } else if members.count == 1, canScale(top) {
                scale(top, toFit: slot, within: nil)
                scaledNote = ", scaled to fit"
            } else {
                scaledNote = " (too large for the slot, and it can't be rescaled)"
            }
        }
        // Centre what is there now on the slot, or pull it just inside.
        let now = members.compactMap { skin.node(id: $0.id) }
        guard !now.isEmpty else { return }
        let area = now.map(\.rect).reduce(now[0].rect) { $0.union($1) }
        let inside = AutoFix.conform(area, minSide: 0, limit: slot)
        let dx = centre ? slot.midX - area.midX : inside.minX - area.minX
        let dy = centre ? slot.midY - area.midY : inside.minY - area.minY
        if factor >= 0.999, abs(dx) < 0.5, abs(dy) < 0.5 {
            if !quiet { statusMessage = "“\(top.name)” already fits its slot (\(Int(slot.width)) × \(Int(slot.height)))" }
            return
        }
        skin.beginGesture()
        for member in now where skin.canMove(member) {
            skin.setRect(id: member.id, to: member.rect.offsetBy(dx: dx, dy: dy))
        }
        skin.endGesture()
        if !quiet { statusMessage = "Fitted “\(top.name)” to its slot\(scaledNote)" }
    }

    /// Fit several components to their slots, as one undo step.
    func fitToSlots(_ components: [SceneNode]) {
        guard let skin, skin.isEditable, !components.isEmpty else { return }
        guard components.count > 1 else { fitGroupToSlot(containing: components[0]); return }
        let mark = skin.undoMark
        // Fitting moves and rescales entries in place, so their ids stay valid from one to the next.
        for component in components {
            if let current = skin.node(id: component.id) { fitGroupToSlot(containing: current, quiet: true) }
        }
        skin.collapseUndo(since: mark)
        statusMessage = "Fitted \(components.count) components to their slots"
    }

    /// Fit every slot component on the current page into its slot, as one undo step: components (and
    /// multi-entry controls such as a fader or the combobox) that are bound to a parameter and sit near the
    /// 4 x 4 grid. Panels, headings and loose widgets are left alone.
    @discardableResult
    func fitPageToSlots() -> Int {
        guard let skin, skin.isEditable, let tab = skin.currentTab else { return 0 }
        let mark = skin.undoMark
        var handled = Set<String>()
        var fitted = 0
        for node in tab.nodes where node.depth == 0 && !handled.contains(node.id) {
            guard let current = skin.node(id: node.id) else { continue }
            let members = [current] + skin.companions(of: current)
            handled.formUnion(members.map(\.id))
            let union = members.map(\.rect).reduce(current.rect) { $0.union($1) }
            let slot = SlotGrid.limit(for: union, groups: tab.qlinkBounds) ?? SkinDocument.nearestSlot(to: union)
            let bound = members.contains { $0.handle != nil }
            guard bound, members.count > 1 || current.isContainer, !current.isImported,
                  union.width <= slot.width + 62, union.height <= slot.height + 53,
                  hypot(slot.midX - union.midX, slot.midY - union.midY) <= 180 else { continue }
            fitGroupToSlot(containing: current, quiet: true)
            fitted += 1
        }
        skin.collapseUndo(since: mark)
        statusMessage = fitted == 0 ? "Nothing on this page needed fitting" : "Fitted \(fitted) component\(fitted == 1 ? "" : "s") to their slots"
        return fitted
    }
}
