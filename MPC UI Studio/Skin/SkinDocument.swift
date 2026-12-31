//
//  SkinDocument.swift
//  MPC UI Studio
//
//  The editable TUI.json.  All edits are made on the JSON tree itself and the
//  scene is re-derived, so unknown keys, duplicate "version" keys and key
//  order are always preserved.  Undo/redo keep cheap copy-on-write snapshots.
//

import CoreGraphics
import Foundation
import Observation

enum SkinError: LocalizedError {
    case notFound(URL)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .notFound(let url): "No TUI.json found in \(url.lastPathComponent)"
        case .invalid(let message): message
        }
    }
}

@Observable
final class SkinDocument {

    // MARK: State

    /// Folder that holds the skin files; image paths in the skin are relative to it.
    let folder: URL
    /// Which file this document edits: the touch UI or one of the desktop layouts.
    let file: SkinFileKind
    private(set) var tui: JSON
    private(set) var qlinks: JSON?
    private(set) var tabs: [SkinTab] = []
    var params: ParameterTable
    /// When false (generated output) edits are disabled and the canvas is a preview.
    var isEditable: Bool

    var currentTabIndex = 0 { didSet { if currentTabIndex != oldValue { frameSelection = [] } } }
    var selection: Set<String> = []
    /// The Q-Link focus frame being edited on the canvas (indexes into the page's frames), while the Q-Links panel is open.
    var frameSelection: Set<Int> = []
    /// Layers switched off in the editor to see what lies beneath. Only the canvas is affected: the skin file is
    /// never changed, and a hidden layer is still built into the plugin.
    private(set) var hiddenIDs: Set<String> = []
    /// The value each state parameter of a page is viewed at on the canvas (parameter index → step), such as
    /// MPE On = Off. Entries that only show in another state are left out, as the MPC would. Editor only.
    var viewedStates: [Int: Int] = [:]
    /// Items added while a state is viewed are written to show only in that state.
    var newItemsInViewedStateOnly = false
    @ObservationIgnored var stateHiddenCache: (key: String, ids: Set<String>)?
    private(set) var isDirty = false
    private(set) var revision = 0
    /// Colour by group: when set, every card in a Q-Link frame gets an outline in its frame's colour, and every edit
    /// writes the outlines again from the cards as they are. Touch skins only.
    private(set) var groupOutline: GroupOutline.Settings?

    /// Definition keys supplied by imported files (shared overlays), loaded once.
    private var importedKeys: Set<String> = []

    /// What one undo step restores: the skin and, when it has one, its Q-Links.
    private struct Snapshot { var tui: JSON; var qlinks: JSON? }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private var snapshot: Snapshot { Snapshot(tui: tui, qlinks: qlinks) }
    private var gestureOpen = false

    var canUndo: Bool { !undoStack.isEmpty }
    /// The skin now and in every undo and redo step: the pictures they name must stay on disk.
    var treesInHistory: [JSON] {
        ([snapshot] + undoStack + redoStack).flatMap { [$0.tui] + ($0.qlinks.map { [$0] } ?? []) }
    }
    var canRedo: Bool { !redoStack.isEmpty }

    var currentTab: SkinTab? { tabs.indices.contains(currentTabIndex) ? tabs[currentTabIndex] : nil }

    var selectedNodes: [SceneNode] {
        guard let tab = currentTab else { return [] }
        return tab.nodes.filter { selection.contains($0.id) }
    }

    // MARK: Loading

    init(folder: URL, tui: JSON, qlinks: JSON?, params: ParameterTable, isEditable: Bool = true, file: SkinFileKind = .touch) {
        self.folder = folder
        self.file = file
        self.tui = tui
        self.qlinks = qlinks
        self.params = params
        self.isEditable = isEditable
        self.importedKeys = SkinScene.importedKeys(in: tui, folder: folder)
        self.groupOutline = file == .touch ? GroupOutline.detect(in: tui) : nil
        rebuild()
    }

    /// Open a skin folder: the folder itself, its "Plugin Skins" child, or "skins".
    static func open(_ location: URL, file: SkinFileKind = .touch, isEditable: Bool = true) throws -> SkinDocument {
        let folder = try skinFolder(in: location, containing: file)
        let tui = try JSONParser.parse(try Data(contentsOf: folder.appending(path: file.rawValue)))
        guard tui["pageData"] != nil else { throw SkinError.invalid("\(file.rawValue) has no pageData object") }
        // Q-Links belong to the touch UI only.
        let qlinks = file == .touch
            ? (try? Data(contentsOf: folder.appending(path: "Q-Links.json"))).flatMap { try? JSONParser.parse($0) }
            : nil
        let params = ParameterTable.discover(near: location)
        return SkinDocument(folder: folder, tui: tui, qlinks: qlinks, params: params, isEditable: isEditable, file: file)
    }

    /// The folder holding `file`: the location itself, its "Plugin Skins" child, or "skins".
    static func skinFolder(in location: URL, containing file: SkinFileKind) throws -> URL {
        let fm = FileManager.default
        let candidates = [location, location.appending(path: "Plugin Skins"), location.appending(path: "skins")]
        guard let folder = candidates.first(where: { fm.fileExists(atPath: $0.appending(path: file.rawValue).path) }) else {
            throw SkinError.notFound(location)
        }
        return folder
    }

    /// Skin files present at a project or skin folder (touch first).
    static func availableFiles(at location: URL) -> [SkinFileKind] {
        let candidates = [location, location.appending(path: "Plugin Skins"), location.appending(path: "skins")]
        for folder in candidates {
            let found = SkinFileKind.existing(in: folder)
            if !found.isEmpty { return found }
        }
        return []
    }

    /// A blank skin with one empty tab, ready to receive components.
    static func blank(in folder: URL, tabName: String = "Main", background: String = "ff1e1d1e") -> SkinDocument {
        let tui = SkinTemplates.blankTUI(tabName: tabName, background: background)
        // No Q-Links.json: the SDK generator (or the agent) owns the knob mapping.
        return SkinDocument(folder: folder, tui: tui, qlinks: nil,
                            params: ParameterTable.discover(near: folder))
    }

    /// Create and save a new, empty desktop layout next to the project's other skin files.
    /// Fails if the file already exists, so nothing is ever overwritten.
    static func createDesktopLayout(_ kind: SkinFileKind, at location: URL, background: String = "ff1e1d1e") throws -> SkinDocument {
        precondition(kind.isDesktop, "Only desktop layouts are created here")
        let folder = (try? skinFolder(in: location, containing: .touch)) ?? location
        let url = folder.appending(path: kind.rawValue)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw SkinError.invalid("\(kind.rawValue) already exists")
        }
        let tui = SkinTemplates.blankDesktop(tabName: "Main", background: background,
                                             size: kind.defaultSize, scale: kind.defaultScale)
        let document = SkinDocument(folder: folder, tui: tui, qlinks: nil,
                                    params: ParameterTable.discover(near: location), file: kind)
        try document.save()
        return document
    }

    // MARK: Saving

    /// Write TUI.json (keeping a one-time backup of the original) and Q-Links.json.
    func save() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let tuiURL = folder.appending(path: file.rawValue)
        let backup = folder.appending(path: file.rawValue + ".original")
        if fm.fileExists(atPath: tuiURL.path), !fm.fileExists(atPath: backup.path) {
            try fm.copyItem(at: tuiURL, to: backup)
        }
        // On the touch screen, menu overlays open with an empty handle as in Akai's own skins (or the MPC lists no names).
        try JSONWriter.data(file.isDesktop ? tui : MenuOverlayHandles.fixed(tui).tree, trailingNewline: true).write(to: tuiURL, options: .atomic)
        if let qlinks {
            try JSONWriter.data(qlinks).write(to: folder.appending(path: "Q-Links.json"), options: .atomic)
        }
        isDirty = false
    }

    // MARK: Editing core

    private func rebuild() {
        tabs = SkinScene.tabs(from: tui, imported: importedKeys)
        if currentTabIndex >= tabs.count { currentTabIndex = max(0, tabs.count - 1) }
        let valid = Set((currentTab?.nodes ?? []).map(\.id))
        selection = selection.intersection(valid)
        revision += 1
    }

    /// Apply a mutation to the TUI tree as one undo step (or as part of the open gesture).
    func edit(_ change: (inout JSON) -> Void) { edit(change, qlinks: nil) }

    /// Change the skin and/or its Q-Links together, as one undo step. A skin without a Q-Links.json
    /// starts from `QLinks.blank` when `qlinks` is given.
    func edit(_ change: (inout JSON) -> Void, qlinks qlinkChange: ((inout JSON) -> Void)?) {
        guard isEditable else { return }
        let before = snapshot
        var copy = tui
        change(&copy)
        if let groupOutline, file == .touch { GroupOutline.sync(&copy, settings: groupOutline) }
        tui = copy
        if let qlinkChange {
            var q = qlinks ?? QLinks.blank(for: SkinScene.tabs(from: tui, imported: importedKeys))
            qlinkChange(&q)
            qlinks = q
        }
        guard tui != before.tui || qlinks != before.qlinks else { return }
        if !gestureOpen {
            undoStack.append(before)
            if undoStack.count > 200 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        isDirty = true
        rebuild()
    }

    /// Switch colour by group on (with these colours and thickness), change it, or switch it off with nil. One undo step.
    func setGroupOutline(_ settings: GroupOutline.Settings?) {
        guard isEditable, file == .touch else { return }
        groupOutline = settings
        // Writing the outlines (or, switched off, removing them) is part of the edit itself; this makes sure it runs now.
        edit { tree in if settings == nil { GroupOutline.sync(&tree, settings: nil) } }
    }

    /// Group many `edit` calls (a drag) into a single undo step.
    func beginGesture() {
        guard isEditable, !gestureOpen else { return }
        undoStack.append(snapshot)
        gestureOpen = true
    }

    /// Undo steps recorded so far; pair with `collapseUndo(since:)` to make several edits one step.
    var undoMark: Int { undoStack.count }

    /// Merge every undo step added since `mark` into one, so a batch of edits undoes together.
    func collapseUndo(since mark: Int) {
        guard !gestureOpen, undoStack.count > mark + 1, mark >= 0 else { return }
        undoStack.removeSubrange((mark + 1)...)
    }

    func endGesture() {
        guard gestureOpen else { return }
        gestureOpen = false
        // Discard the snapshot when the gesture changed nothing.
        if let last = undoStack.last, last.tui == tui, last.qlinks == qlinks { undoStack.removeLast() }
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(snapshot)
        tui = previous.tui
        qlinks = previous.qlinks
        groupOutline = file == .touch ? GroupOutline.detect(in: tui) : nil
        isDirty = true
        rebuild()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(snapshot)
        tui = next.tui
        qlinks = next.qlinks
        groupOutline = file == .touch ? GroupOutline.detect(in: tui) : nil
        isDirty = true
        rebuild()
    }

    // MARK: Queries

    /// The JSON at a node's path (its `componentsData` entry).
    func entry(at path: JSONPath) -> JSON? { tui.value(at: path) }

    func node(id: String) -> SceneNode? { currentTab?.nodes.first(where: { $0.id == id }) }

    /// Topmost editable node under a point (later entries paint on top).
    func hitTest(_ point: CGPoint) -> SceneNode? {
        guard let tab = currentTab else { return nil }
        let candidates = tab.nodes.filter { !isHidden($0) }
        let clickable = candidates.filter { !$0.isGroupOutline }
        return clickable.last(where: { $0.rect.contains(point) && !$0.isContainer })
            ?? clickable.last(where: { $0.rect.contains(point) })
    }

    // MARK: Hiding layers in the editor

    /// True for a layer hidden by hand or left out of the viewed state, and for everything inside one.
    func isHidden(_ node: SceneNode) -> Bool {
        isHiddenByHand(node) || isHiddenByState(node)
    }

    /// True for a layer switched off with the eye in Layers, and for everything inside it.
    func isHiddenByHand(_ node: SceneNode) -> Bool {
        !hiddenIDs.isEmpty && hiddenIDs.contains { node.id == $0 || node.id.hasPrefix($0 + "/") }
    }

    /// Hide the given layers, or show them again when all of them are already hidden.
    func toggleHidden(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        if ids.isSubset(of: hiddenIDs) { hiddenIDs.subtract(ids) } else { hiddenIDs.formUnion(ids) }
    }

    func showAllLayers() { hiddenIDs.removeAll() }

    // MARK: Geometry edits

    /// Entries with proportional or relative bounds are left alone: converting
    /// them silently would change how the MPC lays them out.
    func canMove(_ node: SceneNode) -> Bool { isEditable && node.boundsKind == "Absolute" }

    func move(ids: Set<String>, by delta: CGSize) {
        guard let tab = currentTab else { return }
        var targets = tab.nodes.filter { ids.contains($0.id) && canMove($0) }
        // A component moves as one thing: when it is selected, its parts (selected along with it) are carried by
        // it. Moving them as well would shift them twice, and inside a shared definition, for every copy.
        let movingTops = Set(targets.filter { $0.depth == 0 }.map(\.id))
        if !movingTops.isEmpty {
            targets.removeAll { $0.depth > 0 && topLevelNode(of: $0).map { movingTops.contains($0.id) } == true }
        }
        guard !targets.isEmpty else { return }
        edit { tree in
            for node in targets {
                let path = node.path + [.key("bounds"), .key("bounds")]
                guard let text = tree.value(at: path)?.stringValue, var r = RectString.parse(text) else { continue }
                r.origin.x += delta.width
                r.origin.y += delta.height
                tree.setValue(.string(RectString.format(r)), at: path)
            }
        }
    }

    /// Set a node's rectangle in tab coordinates.
    func setRect(id: String, to newRect: CGRect) {
        guard let node = node(id: id), canMove(node) else { return }
        let dx = newRect.minX - node.rect.minX, dy = newRect.minY - node.rect.minY
        edit { tree in
            let path = node.path + [.key("bounds"), .key("bounds")]
            guard let text = tree.value(at: path)?.stringValue, var local = RectString.parse(text) else { return }
            local.origin.x += dx
            local.origin.y += dy
            local.size = CGSize(width: max(1, newRect.width), height: max(1, newRect.height))
            tree.setValue(.string(RectString.format(local)), at: path)
        }
    }

    // MARK: Property edits

    /// Set a key inside the widget's `data` object.
    func setData(_ key: String, _ value: JSON, on node: SceneNode) {
        // The path setter appends the key when the data object exists but lacks it.
        edit { $0.setValue(value, at: node.path + [.key("componentData"), .key("data"), .key(key)]) }
    }

    func rename(_ node: SceneNode, to name: String) {
        edit { $0.setValue(.string(name), at: node.path + [.key("componentData"), .key("name")]) }
    }

    func setBoundsField(_ key: String, _ value: String, on node: SceneNode) {
        edit { $0.setValue(.string(value), at: node.path + [.key("bounds"), .key(key)]) }
    }

    /// Bind the entry's `Data` handle to a parameter index.
    func bind(_ node: SceneNode, toParameter index: Int) {
        wire(node, input: "Data", toParameter: index)
    }

    // MARK: Structure edits

    func delete(ids: Set<String>) {
        guard let tab = currentTab else { return }
        // Delete from the highest index so earlier paths stay valid.
        // The layers list selects a whole component on the first click, so what is selected is what goes.
        // A part inside a component (its label, its focus frame) stands for the component it belongs to.
        var all = ids
        for id in ids {
            guard let at = tab.nodes.firstIndex(where: { $0.id == id }), tab.nodes[at].depth > 0,
                  let top = tab.nodes[..<at].last(where: { $0.depth == 0 }) else { continue }
            all.insert(top.id)
        }
        let targets = tab.nodes.filter { all.contains($0.id) && $0.depth == 0 }
            .sorted { lastIndex($0.path) > lastIndex($1.path) }
        edit { tree in for node in targets { tree.removeValue(at: node.path) } }
        selection.subtract(all)
    }

    func duplicate(ids: Set<String>, offset: CGSize = CGSize(width: 24, height: 24)) {
        guard let tab = currentTab else { return }
        let listPath = tab.rootPath + [.key("componentsData")]
        let targets = tab.nodes.filter { ids.contains($0.id) && $0.depth == 0 }
        var created: [String] = []
        edit { tree in
            guard var list = tree.value(at: listPath)?.arrayValue else { return }
            for node in targets {
                guard var copy = tree.value(at: node.path) else { continue }
                let boundsPath: JSONPath = [.key("bounds"), .key("bounds")]
                if let text = copy.value(at: boundsPath)?.stringValue, var r = RectString.parse(text) {
                    r.origin.x += offset.width; r.origin.y += offset.height
                    copy.setValue(.string(RectString.format(r)), at: boundsPath)
                }
                if let name = copy.value(at: [.key("componentData"), .key("name")])?.stringValue {
                    copy.setValue(.string(name + " copy"), at: [.key("componentData"), .key("name")])
                }
                list.append(copy)
                created.append("t\(tab.index)/\(list.count - 1)")
            }
            tree.setValue(.array(list), at: listPath)
        }
        selection = Set(created)
    }

    /// Change paint order: positive = towards the top.
    func reorder(id: String, by step: Int) {
        guard let tab = currentTab, let node = node(id: id), node.depth == 0, let from = node.path.last,
              case .index(let i) = from else { return }
        let listPath = tab.rootPath + [.key("componentsData")]
        var movedTo = i
        edit { tree in
            guard var list = tree.value(at: listPath)?.arrayValue else { return }
            let j = max(0, min(list.count - 1, i + step))
            guard j != i else { return }
            list.insert(list.remove(at: i), at: j)
            tree.setValue(.array(list), at: listPath)
            movedTo = j
        }
        selection = ["t\(tab.index)/\(movedTo)"]
    }

    func setTabName(_ name: String, tab: SkinTab) {
        edit { $0.setValue(.string(name), at: tab.tabPath + [.key("tabName")]) }
    }

    func addTab(named name: String) {
        guard let template = SkinTemplates.blankTUI(tabName: name, background: tabs.first?.backgroundColour ?? "ff1e1d1e")["pageData"]?["tabs"]?[0] else { return }
        let nextKey = (tabs.map(\.fnKeyIndex).max() ?? -1) + 1
        edit { tree in
            guard var list = tree.value(at: [.key("pageData"), .key("tabs")])?.arrayValue else { return }
            var tab = template
            tab.setValue(.int(nextKey), at: [.key("fnKeyIndex")])
            list.append(tab)
            tree.setValue(.array(list), at: [.key("pageData"), .key("tabs")])
        }
        currentTabIndex = tabs.count - 1
        selection = []
    }

    private func lastIndex(_ path: JSONPath) -> Int {
        if case .index(let i)? = path.last { return i }
        return 0
    }

    // MARK: Resources

    func imageURL(_ relative: String) -> URL? {
        guard !relative.isEmpty else { return nil }
        return folder.appending(path: relative)
    }

    /// Pictures in a skin folder, as the paths widgets use ("studio/knob.png"), sorted.
    nonisolated static func images(in folder: URL) -> [String] {
        let fm = FileManager.default
        guard let items = fm.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var names: [String] = []
        for case let url as URL in items where ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) {
            names.append(url.path.replacingOccurrences(of: folder.path + "/", with: ""))
        }
        return names.sorted()
    }
}

// MARK: - Templates

enum SkinTemplates {

    private static func background(_ colour: String) -> JSON {
        let image = JSON.object(JSONObject(pairs: [("version", .int(1)), ("colour", .string(colour)), ("image", .string(""))]))
        return .object(JSONObject(pairs: [("version", .int(1)), ("focussed", image), ("unfocussed", image)]))
    }

    /// A valid desktop layout: one tab (version 3) with its own design size and scale. The root
    /// component lives in the local definitions and the tab points at it by `componentName`,
    /// the shape shipped plugins use.
    static func blankDesktop(tabName: String, background colour: String, size: CGSize, scale: Double) -> JSON {
        let componentName = "main"
        let root = JSON.object(JSONObject(pairs: [
            ("version", .int(1)),
            ("actions", .array([])),
            ("backgroundData", background(colour)),
            ("ignoreMousePresses", .bool(false)),
            ("componentsData", .array([]))
        ]))
        let tab = JSON.object(JSONObject(pairs: [
            ("version", .int(3)),
            ("tabName", .string(tabName)),
            ("fnKeyIndex", .int(0)),
            ("fnKeySubIndex", .int(0)),
            ("qlinkBoundsData", .array([])),
            ("componentName", .string(componentName)),
            ("initialSize", .string(RectString.format(CGRect(origin: .zero, size: size)))),
            ("scale", .double(scale))
        ]))
        let definition = JSON.object(JSONObject(pairs: [("key", .string(componentName)), ("value", root)]))
        let definitions = JSON.object(JSONObject(pairs: [
            ("version", .int(2)), ("importFiles", .array([])), ("localComponentDefinitions", .array([definition]))
        ]))
        let pageData = JSON.object(JSONObject(pairs: [
            ("version", .int(1)),
            ("componentDefinitions", definitions),
            ("info", .object(JSONObject(pairs: [("version", .int(1)), ("type", .string("CompleteDescription"))]))),
            ("tabs", .array([tab]))
        ]))
        return .object(JSONObject(pairs: [("pageData", pageData)]))
    }

    /// A valid TUI.json with a single empty tab (version-1 inline root, the shape the SDK generator writes).
    static func blankTUI(tabName: String, background colour: String) -> JSON {
        let root = JSON.object(JSONObject(pairs: [
            ("version", .int(2)),
            ("actions", .array([])),
            ("backgroundData", background(colour)),
            ("ignoreMousePresses", .bool(false)),
            ("disableCoarseDataWheel", .bool(false)),
            ("componentsData", .array([]))
        ]))
        let tab = JSON.object(JSONObject(pairs: [
            ("version", .int(1)),
            ("tabName", .string(tabName)),
            ("fnKeyIndex", .int(0)),
            ("fnKeySubIndex", .int(0)),
            ("componentDefinition", root),
            ("qlinkBoundsData", .array([]))
        ]))
        let definitions = JSON.object(JSONObject(pairs: [
            ("version", .int(2)), ("importFiles", .array([])), ("localComponentDefinitions", .array([]))
        ]))
        let pageData = JSON.object(JSONObject(pairs: [
            ("version", .int(1)),
            ("componentDefinitions", definitions),
            ("replacementStrings", .array([])),
            ("info", .object(JSONObject(pairs: [("version", .int(1)), ("type", .string("CompleteDescription"))]))),
            ("tabs", .array([tab]))
        ]))
        return .object(JSONObject(pairs: [("pageData", pageData)]))
    }
}
