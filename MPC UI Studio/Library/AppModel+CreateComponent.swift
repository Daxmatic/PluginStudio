//
//  AppModel+CreateComponent.swift
//  MPC UI Studio
//
//  Create a component of your own inside the skin: the selected widgets (say a button and its value label)
//  become one shared definition, and the page gets a single named instance of it, bound to the parameter the
//  widgets used. Duplicate the instance, rename it (B1, B2, …) and bind each copy to its own parameter; they all
//  share the definition, so restyling one restyles every copy.
//

import CoreGraphics
import Foundation

extension AppModel {

    /// Why the selection cannot become a component, or nil when it can.
    func createComponentProblem(for nodes: [SceneNode]) -> String? {
        guard let skin, skin.isEditable else { return "This skin is read-only." }
        let usable = nodes.filter { $0.depth == 0 && $0.boundsKind == "Absolute" && !$0.isImported }
        if usable.isEmpty { return "Select widgets that sit directly on the page." }
        return nil
    }

    /// Turn `nodes` into a shared component called `name` and put one instance of it where they were.
    /// One undo step. Returns the instance's id, or nil with `lastError` set.
    @discardableResult
    func createComponent(named rawName: String, from nodes: [SceneNode]) -> String? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let skin, !name.isEmpty else { return nil }
        if let problem = createComponentProblem(for: nodes) { lastError = problem; return nil }
        let usable = nodes.filter { $0.depth == 0 && $0.boundsKind == "Absolute" && !$0.isImported }
            .sorted { Self.listIndex($0) < Self.listIndex($1) }
        let union = usable.dropFirst().reduce(usable[0].rect) { $0.union($1.rect) }

        // The parameter the widgets share becomes the component's own "Data"; the instance supplies it.
        let primary = usable.compactMap { $0.handle.flatMap(ParameterTable.parameterIndex(of:)) }.first

        var parts: [JSON] = []
        for node in usable {
            guard var entry = skin.entry(at: node.path) else { continue }
            ComponentCapture.setBounds(node.rect.offsetBy(dx: -union.minX, dy: -union.minY), on: &entry)
            if let primary, entry["handle remapping"]?["map"]?.arrayValue?.contains(where: {
                $0["key"]?.stringValue == "Data" && $0["value"]?.stringValue == "Parameter \(primary)"
            }) == true {
                // Inside the definition the widget reads "Data" straight from its instance.
                entry.setValue(.array([]), at: [.key("handle remapping"), .key("map")])
            }
            // Inside a component only the component itself takes hardware focus (as in the example skins).
            entry.setValue(.string("No"), at: [.key("bounds"), .key("acceptsHWFocus")])
            parts.append(entry)
        }
        guard !parts.isEmpty else { return nil }

        // A focus frame over the whole component, shown while it has focus, like the example skins have.
        if !usable.contains(where: { $0.type == "Focus" }) {
            let focusData = JSON.object(JSONObject(pairs: [
                ("version", .int(1)), ("backgroundColour", .string("00000000")), ("outlineColour", .string("00000000")),
                ("backgroundInset", .double(2)), ("outlineThickness", .double(0))
            ]))
            var focus = EntryBuilder.entry(name: "Focus", type: "Focus", data: focusData,
                                           rect: CGRect(origin: .zero, size: union.size), parameter: nil, focusable: false)
            focus.setValue(.string("WhenFocussed"), at: [.key("bounds"), .key("whenVisible")])
            parts.insert(focus, at: 0)
        }

        // What a tap does is set on the component itself: a lone on/off button toggles, a knob or fader is
        // grabbed by the Q-Link handler. Radio groups keep their own buttons' taps.
        func action(_ event: String, _ handler: String) -> JSON {
            .object(JSONObject(pairs: [("version", .int(1)), ("onAction", .string(event)), ("handler", .string(handler)),
                                       ("handleName", .string("Data")), ("additionalData", .string(""))]))
        }
        let buttons = usable.filter { $0.category == .button }
        let loneToggle = buttons.count == 1 && buttons[0].data["numButtonsInGroup"]?.intValue ?? 1 == 1
        var actions: [JSON] = []
        if loneToggle {
            actions = [action("Mouse Down", "Toggle Switch"), action("Enter Pressed", "Toggle Switch")]
        } else if buttons.isEmpty, usable.contains(where: { $0.category == .knob || $0.category == .slider }) {
            actions = [action("Mouse Down", "Q-Link")]
        }

        let taken = Set(skin.tui["pageData"].map(SkinScene.localDefinitions)?.keys.map { $0 } ?? [])
        let base = name.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        var key = base
        var n = 2
        while taken.contains(key) { key = "\(base)_\(n)"; n += 1 }

        let none = JSON.object(JSONObject(pairs: [("version", .int(1)), ("colour", .string("0")), ("image", .string(""))]))
        let definition = JSON.object(JSONObject(pairs: [
            ("version", .int(2)), ("actions", .array(actions)),
            ("backgroundData", .object(JSONObject(pairs: [("version", .int(1)), ("focussed", none), ("unfocussed", none)]))),
            ("ignoreMousePresses", .bool(false)), ("disableCoarseDataWheel", .bool(false)),
            ("componentsData", .array(parts))
        ]))
        let instance = EntryBuilder.entry(
            name: name, type: key,
            data: .object(JSONObject(pairs: [("version", .int(1)), ("handleName", .string("Data"))])),
            rect: union, parameter: primary)
        let generated = GeneratedComponent(
            entries: [instance],
            definitions: [.object(JSONObject(pairs: [("key", .string(key)), ("value", definition)]))],
            bounds: union)
        guard skin.addComponent(generated, replacingEntries: usable) else {
            lastError = "The page changed while you were naming the component. Select the widgets again."
            return nil
        }
        statusMessage = "Created component “\(name)”. Duplicate it and rename the copies; each keeps its own parameter"
        return skin.currentTab?.nodes.first { $0.depth == 0 && $0.type == key }?.id
    }

    private static func listIndex(_ node: SceneNode) -> Int {
        if case .index(let i)? = node.path.last { return i }
        return 0
    }
}

// MARK: - Paged list

extension AppModel {

    /// Spread `components` over pages of `rowsPerPage` rows that share the same places: the first page keeps where
    /// the first components are, and each later page is moved onto those same places. Every component is shown only
    /// while `pageParameter` equals its page, so one choice parameter on the plugin side flips the whole list
    /// (this is how the OB-Xd BROWSE list works; a prev/next button on that parameter steps through it).
    /// Reading order is top to bottom, then left to right. One undo step. Returns the number of pages, or 0.
    @discardableResult
    func makePagedList(of components: [SceneNode], rowsPerPage: Int, pageParameter: Int) -> Int {
        guard let skin, skin.isEditable, rowsPerPage >= 1, components.count > rowsPerPage else { return 0 }
        let tops = skin.componentTops(of: components).filter { $0.boundsKind == "Absolute" }
        let ordered = tops.sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
        guard ordered.count > rowsPerPage else { return 0 }
        let pages = (ordered.count + rowsPerPage - 1) / rowsPerPage
        let available = skin.params.parameter(at: pageParameter)?.choices.count ?? 0
        let count = max(pages, available, 2)

        skin.beginGesture()
        for (i, node) in ordered.enumerated() {
            let page = i / rowsPerPage
            let place = ordered[i % rowsPerPage].rect
            if page > 0 { skin.setRect(id: node.id, to: CGRect(origin: place.origin, size: node.rect.size)) }
            skin.showOnly(node, whenParameter: pageParameter, equals: page, of: count)
        }
        skin.endGesture()
        statusMessage = "Paged list: \(ordered.count) rows on \(pages) pages of \(rowsPerPage), shown by Parameter \(pageParameter)"
        return pages
    }
}
