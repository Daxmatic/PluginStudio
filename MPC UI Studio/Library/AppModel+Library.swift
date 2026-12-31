//
//  AppModel+Library.swift
//  MPC UI Studio
//
//  Putting library items and saved components on the page, and swapping components for others.
//

import AppKit
import Foundation

extension AppModel {

    // MARK: Library insertion

    /// Generate a library component on a background task, write its artwork next
    /// to the skin, and insert (or swap) it in the current tab.
    /// `fitting` scales the result (artwork included) to fit that rectangle, centred on it.
    /// `replacing` are the entries a swap takes away, picked when the swap started; if the page changed while the
    /// new one was being made, nothing is replaced and the user is asked to swap again.
    func insert(_ item: LibraryItem, options: LibraryOptions, replacing old: [SceneNode] = [], fitting target: CGRect? = nil, within container: CGRect? = nil) {
        guard let skin, skin.isEditable else { return }
        let theme = self.theme
        var resolved = options
        if item.bindsParameter, resolved.parameter == nil { resolved.bindFreeParameters(for: item, in: skin) }
        let finalOptions = resolved
        let folder = skin.folder

        Task {
            let component = await item.render(theme, finalOptions, fittedInto: target, within: container)
            guard let component else { lastError = "Could not render “\(item.title)”."; return }
            do {
                try AssetWriter.write(component.assets, into: folder)
                // A bank's buttons each have their own parameter, so Redraw can't yet tell one bank from four
                // separate buttons: it is not offered for banks.
                if item.parameterCount == 1 {
                    origins(for: skin).record(GeneratedOrigin(item: item.id, options: finalOptions), forPaths: component.assets.keys)
                }
                images.invalidate()
                guard skin.addComponent(component, replacingEntries: old) else {
                    lastError = "The page changed while “\(item.title)” was being made, so nothing was swapped. Swap again."
                    return
                }
                statusMessage = old.isEmpty ? "Added \(item.title)" : "Swapped in \(item.title)"
            } catch {
                lastError = "Could not write artwork: \(error.localizedDescription)"
            }
        }
    }

    /// Save the selected widgets as a reusable component.
    func saveSelectionAsComponent(named name: String) {
        guard let skin else { return }
        do {
            let saved = try components.save(name: name, from: skin, nodes: skin.selectedNodes)
            statusMessage = "Saved “\(saved.name)” to My Components"
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Insert a saved component into the current tab.
    func insert(_ component: SavedComponent) {
        guard let skin, skin.isEditable else { return }
        let count = skin.currentTab?.nodes.count ?? 0
        let origin = CGPoint(x: 60 + CGFloat(count % 8) * 28, y: 60 + CGFloat(count % 8) * 28)
        do {
            let generated = try components.instantiate(component, at: origin, in: skin)
            try AssetWriter.write(generated.assets, into: skin.folder)
            images.invalidate()
            skin.addComponent(generated)
            statusMessage = "Added \(component.name)"
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// How many widgets, across all tabs, use the shared component definition `name`.
    func uses(ofSharedDefinition name: String) -> Int {
        (skin?.tabs ?? []).reduce(0) { $0 + $1.nodes.filter { $0.type == name }.count }
    }

    /// Whether `node` is part of a shared definition and can be restyled everywhere.
    func canSwapEverywhere(_ node: SceneNode) -> Bool {
        node.depth > 0 && node.sharedDefinition != nil && node.boundsKind == "Absolute" && !node.isContainer
    }

    /// Replace a widget inside a shared component with a library item, so every use of the component
    /// changes at once. The new artwork is scaled to the old widget's box. It reads its value through the
    /// component's own "Data" handle, so each use keeps the parameter it is bound to.
    func swapEverywhere(_ node: SceneNode, with item: LibraryItem) {
        guard let skin, skin.isEditable, canSwapEverywhere(node),
              let old = skin.entry(at: node.path), let local = ComponentCapture.boundsRect(of: old) else { return }
        let theme = self.theme
        var options = LibraryOptions()
        options.parameter = nil                 // the definition's Data handle is remapped per use
        options.origin = local.origin
        let finalOptions = options

        Task {
            let made = await item.render(theme, finalOptions, fittedInto: local)
            guard let component = made else { lastError = "Could not render “\(item.title)”."; return }
            replaceInDefinition(node, with: component, label: item.title)
        }
    }

    /// Same, with one of your saved components. Inside a shared component the widget reads the
    /// component's own "Data" handle, so a saved component can only bring one parameter along,
    /// and it cannot bring shared definitions of its own.
    func swapEverywhere(_ node: SceneNode, with saved: SavedComponent) {
        guard let skin, skin.isEditable, canSwapEverywhere(node),
              let old = skin.entry(at: node.path), let local = ComponentCapture.boundsRect(of: old) else { return }
        do {
            var component = try components.instantiate(saved, at: local.origin, in: skin)
            guard component.definitions.isEmpty else {
                lastError = "“\(saved.name)” contains shared components of its own, which can't go inside another shared component."
                return
            }
            let handles = ComponentCapture.parameterHandles(in: component.entries)
            guard handles.count <= 1 else {
                lastError = "“\(saved.name)” uses \(handles.count) parameters; inside a shared component a widget can read only one."
                return
            }
            // Read the component's Data handle instead of a fixed parameter.
            let table = Dictionary(uniqueKeysWithValues: handles.map { ($0, "Data") })
            component.entries = component.entries.map { entry in
                var entry = ComponentCapture.rewrite(entry, using: table)
                _ = entry.removeValue(at: [.key("handle remapping")])
                return entry
            }
            component = ComponentScaling.fitted(component, into: local)
            replaceInDefinition(node, with: component, label: saved.name)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Put `component`'s entries where `node` sits inside its shared definition. One undo step.
    private func replaceInDefinition(_ node: SceneNode, with component: GeneratedComponent, label: String) {
        guard let skin, case .index(let at)? = node.path.last else { return }
        let listPath = Array(node.path.dropLast())
        var component = component
        if component.entries.count == 1 {
            component.entries[0].setValue(.string(node.name), at: [.key("componentData"), .key("name")])
        }
        do {
            try AssetWriter.write(component.assets, into: skin.folder)
            images.invalidate()
            skin.edit { tree in
                guard var list = tree.value(at: listPath)?.arrayValue, list.indices.contains(at) else { return }
                list.remove(at: at)
                list.insert(contentsOf: component.entries, at: at)
                tree.setValue(.array(list), at: listPath)
            }
            statusMessage = "Restyled “\(node.sharedDefinition ?? "")” with \(label)"
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
        }
    }

    /// Where a component is, independent of its position in the file (which moves when others are swapped).
    private struct Fingerprint {
        let type: String, rect: CGRect, handle: String?
        init(_ node: SceneNode) { type = node.type; rect = node.rect; handle = node.handle }
        @MainActor func locate(in skin: SkinDocument) -> SceneNode? {
            skin.currentTab?.nodes.first { $0.depth == 0 && $0.type == type && $0.rect == rect && $0.handle == handle }
        }
    }

    /// Swap every selected component for the same new one, as one undo step. Each keeps its own parameters and
    /// centre; the new ones are fitted into the old area and then into their slot. Components the new one cannot
    /// replace are left as they were and counted.
    @discardableResult
    func swapAll(_ nodes: [SceneNode], fitToSlot: Bool = true, using swapOne: (SceneNode) -> Void) -> (swapped: Int, left: Int) {
        guard let skin, skin.isEditable else { return (0, 0) }
        let targets = skin.componentTops(of: nodes).filter { !$0.isImported }
        guard !targets.isEmpty else { return (0, 0) }
        let mark = skin.undoMark
        // Each swap takes away its component plus whatever else was selected inside it; the selection changes
        // with every swap, so the original picks are found again before each one.
        let picked = skin.selectedNodes.compactMap { skin.topLevelNode(of: $0) }.map { Fingerprint($0) }
        var pending = targets.map { Fingerprint($0) }
        var made: [Fingerprint] = []
        var failed = 0
        for fingerprint in pending {
            guard let node = fingerprint.locate(in: skin) else { failed += 1; continue }
            lastError = nil
            skin.selection = Set(picked.compactMap { $0.locate(in: skin)?.id })
            swapOne(node)
            if lastError != nil { failed += 1; continue }
            // The inserted entries are selected; the first of them is the component itself.
            let inserted = skin.selectedNodes.filter { $0.depth == 0 }
            if let first = inserted.first(where: { skin.companions(of: $0).isEmpty == false }) ?? inserted.first {
                made.append(Fingerprint(first))
            }
        }
        pending.removeAll()
        var ids: [String] = []
        for fingerprint in made {
            guard let node = fingerprint.locate(in: skin) else { continue }
            if fitToSlot { fitGroupToSlot(containing: node, quiet: true) }
            ids.append(node.id)
        }
        skin.collapseUndo(since: mark)
        let fresh = ids.compactMap { skin.node(id: $0) }
        skin.selection = Set(fresh.flatMap { [$0.id] + skin.companions(of: $0).map(\.id) })
        let done = made.count
        statusMessage = "Swapped \(done) component\(done == 1 ? "" : "s")" + (failed > 0 ? "; left \(failed) alone" : "")
        if failed == 0 { lastError = nil }
        return (done, failed)
    }

    /// Swap every component of the same kind as `reference` on every page, as one undo step.
    func swapAllPages(like reference: SceneNode, using swapOne: (SceneNode) -> Void) {
        guard let skin, skin.isEditable, let top = skin.topLevelNode(of: reference) else { return }
        let type = top.type
        let original = skin.currentTabIndex
        let mark = skin.undoMark
        var swapped = 0, left = 0, pages = 0
        for index in skin.tabs.indices {
            skin.currentTabIndex = index
            let found = skin.components(ofType: type)
            guard !found.isEmpty else { continue }
            let result = swapAll(found, using: swapOne)
            swapped += result.swapped; left += result.left
            if result.swapped > 0 { pages += 1 }
        }
        skin.currentTabIndex = original
        skin.collapseUndo(since: mark)
        statusMessage = "Swapped \(swapped) component\(swapped == 1 ? "" : "s") on \(pages) page\(pages == 1 ? "" : "s")"
            + (left > 0 ? "; left \(left) alone" : "")
    }

    func swapAllPages(like reference: SceneNode, with component: SavedComponent, matchSize: Bool = true) {
        swapAllPages(like: reference) { swap($0, with: component, matchSize: matchSize) }
    }

    func swapAllPages(like reference: SceneNode, with item: LibraryItem, matchSize: Bool = true) {
        swapAllPages(like: reference) { swapNow($0, with: item, matchSize: matchSize) }
    }

    func swapAll(_ nodes: [SceneNode], with component: SavedComponent, matchSize: Bool = true) {
        swapAll(nodes) { swap($0, with: component, matchSize: matchSize) }
    }

    func swapAll(_ nodes: [SceneNode], with item: LibraryItem, matchSize: Bool = true) {
        swapAll(nodes) { swapNow($0, with: item, matchSize: matchSize) }
    }

    /// Replace a top-level widget with one of the saved components, keeping its centre and
    /// pointing the component's first parameter at the same parameter as the old widget.
    func swap(_ node: SceneNode, with component: SavedComponent, matchSize: Bool = true) {
        guard let skin, skin.isEditable else { return }
        let old = skin.entriesReplaced(bySwapping: node)          // the whole component, and whatever else is selected in it
        let area = old.reduce(old.first?.rect ?? node.rect) { $0.union($1.rect) }
        let origin = CGPoint(x: area.midX - component.size.width / 2, y: area.midY - component.size.height / 2)
        do {
            // Every parameter the old widget was wired to carries over, the main one (Data) first.
            var generated = try components.instantiate(component, at: origin, in: skin, bindTo: skin.wiredParameters(of: node))
            if matchSize { generated = ComponentScaling.fitted(generated, into: area, within: skin.currentTab?.row(containing: area)) }
            try AssetWriter.write(generated.assets, into: skin.folder)
            images.invalidate()
            skin.addComponent(generated, replacingEntries: old)
            statusMessage = "Swapped in \(component.name)"
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// What a library item needs to replace `node`: its options (parameter, names, centred origin) and the area it fills.
    private func swapPlan(for node: SceneNode, with item: LibraryItem, skin: SkinDocument) -> (options: LibraryOptions, area: CGRect, old: [SceneNode]) {
        let old = skin.entriesReplaced(bySwapping: node)
        let area = old.reduce(old.first?.rect ?? node.rect) { $0.union($1.rect) }
        var options = LibraryOptions()
        options.parameter = node.handle.flatMap(ParameterTable.parameterIndex(of:))
        if item.parameterCount > 1 {
            // A bank in place of several controls takes their parameters, in the order they were on the page.
            var seen: Set<Int> = []
            let bound = old.compactMap { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) }.filter { seen.insert($0).inserted }
            if let first = bound.first { options.parameter = first }
            options.moreParameters = Array(bound.dropFirst().prefix(item.parameterCount - 1))
        }
        if let parameter = options.parameter, let p = skin.params.parameter(at: parameter), p.isChoice {
            options.fullNames = p.choices
            if case .fits(let labels) = RadioLabelRule.evaluate(choices: p.choices).outcome { options.captions = labels }
        }
        // Centre the replacement on the old control.
        let probe = item.make(theme, { var o = options; o.frames = 2; return o }())
        let size = probe?.bounds.size ?? node.rect.size
        options.origin = CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        return (options, area, old)
    }

    /// Replace a node with another library item, keeping its centre and parameter.
    func swap(_ node: SceneNode, with item: LibraryItem, matchSize: Bool = true) {
        guard let skin else { return }
        let plan = swapPlan(for: node, with: item, skin: skin)
        insert(item, options: plan.options, replacing: plan.old, fitting: matchSize ? plan.area : nil,
               within: skin.currentTab?.row(containing: plan.area))
    }

    /// The same swap, finished before it returns: a batch of swaps needs each one done before the next starts.
    /// `setup` puts back how the old widget was made (bipolar, frame count…) when restyling.
    func swapNow(_ node: SceneNode, with item: LibraryItem, matchSize: Bool = true, setup: GeneratedOrigin? = nil) {
        guard let skin, skin.isEditable else { return }
        var plan = swapPlan(for: node, with: item, skin: skin)
        if let setup { plan.options = setup.applied(to: plan.options) }
        guard var made = item.make(theme, plan.options) else { lastError = "Could not render “\(item.title)”."; return }
        if matchSize { made = ComponentScaling.fitted(made, into: plan.area, within: skin.currentTab?.row(containing: plan.area)) }
        do {
            try AssetWriter.write(made.assets, into: skin.folder)
            if item.parameterCount == 1 {
                origins(for: skin).record(GeneratedOrigin(item: item.id, options: plan.options), forPaths: made.assets.keys)
            }
            images.invalidate()
            skin.addComponent(made, replacingEntries: plan.old)
        } catch {
            lastError = "Could not write artwork: \(error.localizedDescription)"
        }
    }
}
