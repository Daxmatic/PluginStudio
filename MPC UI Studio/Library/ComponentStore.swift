//
//  ComponentStore.swift
//  MPC UI Studio
//
//  "My Components": widgets you have styled (or lifted from any existing
//  plugin skin) saved once and reused in any skin.  Each component is a folder
//  in Application Support holding component.json (entries with positions
//  relative to the group's top-left) plus copies of the artwork it uses.
//
//  Inserting copies the artwork into the target skin (studio/mine/<id>/),
//  rewrites image paths, shifts the bounds to the drop point and rebinds the
//  parameters to free ones, so a saved component never collides with what is
//  already in the skin.
//

import CoreGraphics
import Foundation
import ImageIO
import Observation

// MARK: - Model

nonisolated struct SavedComponent: Identifiable, Equatable, Sendable {
    let id: String
    var name: String
    /// Plugin folder it was captured from.
    var source: String
    var size: CGSize
    var folder: URL
    /// What it is, for grouping the list: "Knobs", "Buttons", "Groups" (several kinds together) and so on.
    var kind: String = "Groups"
}

enum ComponentStoreError: LocalizedError {
    case nothingToSave, missingFile(String), damaged

    var errorDescription: String? {
        switch self {
        case .nothingToSave:
            "Select one or more widgets first."
        case .missingFile(let name): "The saved component is missing \(name)."
        case .damaged: "The saved component could not be read."
        }
    }
}

// MARK: - Pure JSON helpers

nonisolated enum ComponentCapture {

    /// Every string in the tree that names a PNG file, in document order, without duplicates.
    static func imagePaths(in json: JSON) -> [String] {
        var found: [String] = []
        func walk(_ value: JSON) {
            switch value {
            case .string(let s):
                if s.lowercased().hasSuffix(".png"), !found.contains(s) { found.append(s) }
            case .array(let items): items.forEach(walk)
            case .object(let object): object.members.forEach { walk($0.value) }
            default: break
            }
        }
        walk(json)
        return found
    }

    /// Every "Parameter N" the JSON binds to (through remapping or a direct handle), in document order.
    /// Entries and the shared definitions they use are both searched.
    static func parameterHandles(in documents: [JSON]) -> [String] {
        var found: [String] = []
        func isHandle(_ s: String) -> Bool {
            guard s.hasPrefix("Parameter ") else { return false }
            let digits = s.dropFirst("Parameter ".count)
            return !digits.isEmpty && digits.allSatisfy(\.isNumber)
        }
        func walk(_ value: JSON) {
            switch value {
            case .string(let s): if isHandle(s), !found.contains(s) { found.append(s) }
            case .array(let items): items.forEach(walk)
            case .object(let object): object.members.forEach { walk($0.value) }
            default: break
            }
        }
        documents.forEach(walk)
        return found
    }

    /// The type name an entry uses (a built-in widget, or the key of a shared definition).
    static func typeName(of entry: JSON) -> String? { entry["componentData"]?["type"]?.stringValue }

    /// Shared definitions needed by `entries`, including definitions used by those definitions.
    /// Returned as (key, value) in discovery order.
    static func referencedDefinitions(of entries: [JSON], in all: [String: JSON], builtIn: Set<String>) -> [(key: String, value: JSON)] {
        var result: [(key: String, value: JSON)] = []
        var seen = Set<String>()
        func visit(_ list: [JSON]) {
            for entry in list {
                guard let type = typeName(of: entry), !builtIn.contains(type), !seen.contains(type), let definition = all[type] else { continue }
                seen.insert(type)
                result.append((type, definition))
                visit(definition["componentsData"]?.arrayValue ?? [])
            }
        }
        visit(entries)
        return result
    }

    /// Replace string values that match a key in `table`, everywhere in the tree.
    /// Matches are exact, and all replacements happen in a single pass, so a
    /// table like [3→4, 4→5] cannot cascade.
    static func rewrite(_ json: JSON, using table: [String: String]) -> JSON {
        switch json {
        case .string(let s): return table[s].map(JSON.string) ?? json
        case .array(let items): return .array(items.map { rewrite($0, using: table) })
        case .object(let object):
            return .object(JSONObject(object.members.map {
                JSONObject.Member(key: $0.key, value: rewrite($0.value, using: table))
            }))
        default: return json
        }
    }

    static func boundsRect(of entry: JSON) -> CGRect? {
        entry["bounds"]?["bounds"]?.stringValue.flatMap(RectString.parse)
    }

    /// Writes fixed bounds. Proportional entries become absolute, so a saved component
    /// keeps its size wherever it is dropped.
    static func setBounds(_ rect: CGRect, on entry: inout JSON) {
        entry.setValue(.string("Absolute"), at: [.key("bounds"), .key("boundsType")])
        entry.setValue(.string(RectString.format(rect)), at: [.key("bounds"), .key("bounds")])
    }
}

// MARK: - Store

@Observable
final class ComponentStore {

    private(set) var components: [SavedComponent] = []
    let root: URL
    /// Card thumbnails, so scrolling the grid doesn't redraw them. Checked against the component, so a changed one is drawn again.
    @ObservationIgnored private var thumbnailCache: [SavedComponent.ID: (component: SavedComponent, image: CGImage)] = [:]

    init(root: URL? = nil) {
        let base = root ?? AppSupport.directory.appending(path: "Components", directoryHint: .isDirectory)
        self.root = base
        reload()
    }

    func reload() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        components = folders.compactMap { Self.load(folder: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func load(folder: URL) -> SavedComponent? {
        guard let data = try? Data(contentsOf: folder.appending(path: "component.json")),
              let json = try? JSONParser.parse(data) else { return nil }
        return SavedComponent(
            id: folder.lastPathComponent,
            name: json["name"]?.stringValue ?? folder.lastPathComponent,
            source: json["source"]?.stringValue ?? "",
            size: CGSize(width: json["width"]?.doubleValue ?? 0, height: json["height"]?.doubleValue ?? 0),
            folder: folder,
            kind: kind(of: json["entries"]?.arrayValue ?? [], definitions: json["definitions"]?.arrayValue ?? [],
                       name: json["name"]?.stringValue ?? ""))
    }

    /// The kind a saved component is listed under, from the widgets in it. Names, text and pictures that sit
    /// around a control do not count; two different controls together make a "Group". An entry that is a
    /// shared component is looked into, so a style's slot control is listed by the knob or slider inside it.
    /// A name ending in a style's control label ("… - Menu Knob") decides on its own.
    static func kind(of entries: [JSON], definitions: [JSON] = [], name: String = "") -> String {
        if let byName = styleKind(named: name) { return byName }
        func flatten(_ entry: JSON, depth: Int) -> [(category: WidgetCategory, data: JSON?)] {
            let component = entry["componentData"]
            let type = component?["type"]?.stringValue ?? ""
            if depth < 4, let inside = definitions.first(where: { $0["key"]?.stringValue == type })?["value"]?["componentsData"]?.arrayValue {
                return inside.flatMap { flatten($0, depth: depth + 1) }
            }
            return [(WidgetCategory.of(type: type, isContainer: false), component?["data"])]
        }
        let parts = entries.flatMap { flatten($0, depth: 0) }
        let controls = parts.filter { $0.category != .label && $0.category != .image }
        let categories = Set(controls.map(\.category))
        if categories.count > 1 { return "Groups" }
        let hasText = parts.contains { $0.category == .label }
        switch categories.first {
        case .knob:
            return controls.contains { $0.data?["polarity"]?.stringValue == "BiPolar" } ? "Bipolar knobs" : "Knobs"
        case .slider:
            let direction = controls.first.flatMap { $0.data?["direction"]?.stringValue ?? $0.data?["dragOrientation"]?.stringValue }
            return direction == "Horizontal" ? "Horizontal sliders" : "Vertical sliders"
        case .button:
            if controls.count > 1 { return "Radio buttons" }
            return hasText ? "Buttons with text" : "Buttons"
        case .overlay: return "Overlays"
        case .display: return "Displays"
        case .other, .container, .label, .image: return "Other"
        case nil: return parts.contains { $0.category == .label } ? "Text" : "Pictures"
        }
    }

    /// The kind a style-made component's name says ("70s Sunburst - Bipolar Knob"), when it does.
    private static func styleKind(named name: String) -> String? {
        guard let label = name.components(separatedBy: " - ").last, label != name else { return nil }
        switch label.lowercased() {
        case "knob": return "Knobs"
        case "bipolar knob": return "Bipolar knobs"
        case "menu knob": return "Menu knobs"
        case "fader": return "Faders"
        case "toggle": return "Toggles"
        case "combobox": return "Combo boxes"
        case let other where other.hasSuffix("buttons"): return "Radio buttons"
        default: return nil
        }
    }

    // MARK: Save

    /// Capture widgets from a skin. Works on read-only skins too, which is how
    /// widgets are imported from shipped plugins: open the plugin, select, save.
    @discardableResult
    func save(name: String, from skin: SkinDocument, nodes: [SceneNode]) throws -> SavedComponent {
        // Top-level widgets travel with the shared definitions they use. When only widgets inside a
        // shared component are selected (for example its knob), those are saved on their own, as
        // they look on screen, and read one parameter of their own.
        let topLevel = nodes.filter { $0.depth == 0 }
        let inner = nodes.filter { $0.depth > 0 && !$0.isContainer && $0.boundsKind == "Absolute" }
        let usable = topLevel.isEmpty ? inner : topLevel
        let liftedFromDefinition = topLevel.isEmpty
        guard !usable.isEmpty else { throw ComponentStoreError.nothingToSave }

        let origin = CGPoint(x: usable.map(\.rect.minX).min() ?? 0, y: usable.map(\.rect.minY).min() ?? 0)

        // Knobs, buttons and focus frames of one component share a size, so they look like one control.
        let reference = Self.matchedSize(of: usable)
        var resized: [String: Data] = [:]
        var finalRects: [CGRect] = []

        // Entries in paint order, positions relative to the group's top-left.
        var entries: [JSON] = []
        for node in usable.sorted(by: { Self.listIndex($0) < Self.listIndex($1) }) {
            guard var entry = skin.tui.value(at: node.path) else { continue }
            let relative = node.rect.offsetBy(dx: -origin.x, dy: -origin.y)
            ComponentCapture.setBounds(relative, on: &entry)
            if let reference, Self.sizeMatches(node), node.sharedDefinition == nil, node.boundsKind == "Absolute" {
                let factor = min(max(min(reference.width / node.rect.width, reference.height / node.rect.height), 0.25), ComponentScaling.maxFactor)
                if abs(factor - 1) > 0.01 {
                    var own: [String: Data] = [:]
                    for path in ComponentCapture.imagePaths(in: entry) {
                        if let url = skin.imageURL(path), let data = try? Data(contentsOf: url) { own[path] = data }
                    }
                    let scaled = ComponentScaling.scaled(GeneratedComponent(assets: own, entries: [entry], bounds: relative), by: factor,
                                                         centredOn: CGPoint(x: relative.midX, y: relative.midY))
                    resized.merge(scaled.assets) { current, _ in current }
                    entry = scaled.entries.first ?? entry
                }
            }
            finalRects.append(ComponentCapture.boundsRect(of: entry) ?? relative)
            if liftedFromDefinition, entry["componentData"]?["data"]?["handleName"]?.stringValue == "Data" {
                // Inside the definition the widget reads the component's Data handle; on its own it
                // needs a parameter. Using "Parameter 0" as the placeholder, rebound when inserted.
                let pair = JSON.object(JSONObject(pairs: [("key", .string("Data")), ("value", .string("Parameter 0"))]))
                entry.setValue(.object(JSONObject(pairs: [("version", .int(1)), ("map", .array([pair]))])),
                               at: [.key("handle remapping")])
            }
            entries.append(entry)
        }
        // Resizing around each centre can leave the group's top-left behind the origin: measure the result.
        var finalUnion = finalRects.dropFirst().reduce(finalRects.first ?? .zero) { $0.union($1) }
        if finalUnion.minX != 0 || finalUnion.minY != 0 {
            // Move everything back so the group's top-left is (0, 0) again.
            for i in entries.indices {
                if let rect = ComponentCapture.boundsRect(of: entries[i]) {
                    ComponentCapture.setBounds(rect.offsetBy(dx: -finalUnion.minX, dy: -finalUnion.minY), on: &entries[i])
                }
            }
            finalUnion = finalUnion.offsetBy(dx: -finalUnion.minX, dy: -finalUnion.minY)
        }

        // Copy the artwork and point the entries at the copies.
        let id = UUID().uuidString.lowercased()
        let folder = root.appending(path: id, directoryHint: .isDirectory)
        let assets = folder.appending(path: "assets", directoryHint: .isDirectory)
        let fm = FileManager.default
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)

        // Shared definitions the widgets use (custom components inside the skin), transitively.
        let allDefinitions = skin.tui["pageData"].map(SkinScene.localDefinitions) ?? [:]
        var definitions = ComponentCapture.referencedDefinitions(
            of: entries, in: allDefinitions.mapValues(\.value), builtIn: SkinScene.builtInTypes)

        var table: [String: String] = [:]
        let imageSources = entries.flatMap { ComponentCapture.imagePaths(in: $0) }
            + definitions.flatMap { ComponentCapture.imagePaths(in: $0.value) }
        for (i, path) in imageSources.enumerated() where table[path] == nil {
            if let data = resized[path] {
                // Artwork redrawn for the matched size: written from memory, not copied from the skin.
                let flat = "\(i)-\((path as NSString).lastPathComponent)"
                try data.write(to: assets.appending(path: flat))
                table[path] = "assets/\(flat)"
                continue
            }
            guard let source = skin.imageURL(path), fm.fileExists(atPath: source.path) else { continue }
            let flat = "\(i)-\(source.lastPathComponent)"
            try fm.copyItem(at: source, to: assets.appending(path: flat))
            table[path] = "assets/\(flat)"
        }
        entries = entries.map { ComponentCapture.rewrite($0, using: table) }
        definitions = definitions.map { (key: $0.key, value: ComponentCapture.rewrite($0.value, using: table)) }

        // Full choice names for radio groups live in the page's replacementStrings.
        let handles = ComponentCapture.parameterHandles(in: entries + definitions.map(\.value))
        let strings = (skin.tui.value(at: [.key("pageData"), .key("replacementStrings")])?.arrayValue ?? [])
            .filter { handles.contains($0["key"]?.stringValue ?? "") }

        let document = JSON.object(JSONObject(pairs: [
            ("version", .int(1)), ("name", .string(name)),
            ("source", .string(skin.folder.deletingLastPathComponent().lastPathComponent)),
            ("width", .double(finalUnion.width)), ("height", .double(finalUnion.height)),
            ("parameters", .array(handles.map { .string($0) })),
            ("replacementStrings", .array(strings)),
            ("definitions", .array(definitions.map {
                .object(JSONObject(pairs: [("key", .string($0.key)), ("value", $0.value)]))
            })),
            ("entries", .array(entries))
        ]))
        try Data(JSONWriter.string(document, trailingNewline: true).utf8).write(to: folder.appending(path: "component.json"), options: .atomic)
        reload()
        guard let saved = components.first(where: { $0.id == id }) else { throw ComponentStoreError.damaged }
        return saved
    }

    /// Knobs, buttons and focus frames: the widgets that are made the same size inside one saved component.
    private static func sizeMatches(_ node: SceneNode) -> Bool {
        node.type == "Focus" || node.category == .knob || node.category == .button
    }

    /// The size they are matched to: the first knob's, else the largest of them. Nil when fewer than two
    /// of them differ in size (a single widget is saved as it is).
    private static func matchedSize(of nodes: [SceneNode]) -> CGSize? {
        let group = nodes.filter { sizeMatches($0) && $0.sharedDefinition == nil && $0.boundsKind == "Absolute" && $0.rect.width > 0 && $0.rect.height > 0 }
        guard group.count > 1 else { return nil }
        let reference = group.first { $0.category == .knob }?.rect.size
            ?? group.max { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }?.rect.size
        guard let reference, group.contains(where: { abs($0.rect.width - reference.width) > 1 || abs($0.rect.height - reference.height) > 1 }) else { return nil }
        return reference
    }

    private static func listIndex(_ node: SceneNode) -> Int {
        if case .index(let i)? = node.path.last { return i }
        return 0
    }

    // MARK: Rename / delete

    func rename(_ component: SavedComponent, to name: String) {
        let url = component.folder.appending(path: "component.json")
        guard let data = try? Data(contentsOf: url), var json = try? JSONParser.parse(data) else { return }
        _ = json.setValue(.string(name), at: [.key("name")])
        try? Data(JSONWriter.string(json, trailingNewline: true).utf8).write(to: url, options: .atomic)
        reload()
    }

    func delete(_ component: SavedComponent) {
        try? FileManager.default.removeItem(at: component.folder)
        reload()
    }

    // MARK: Insert

    /// Build insertable entries for `skin` with `origin` as the group's top-left.
    /// `bindFirstTo` points the component's first parameter at an existing one (used when swapping),
    /// instead of the next free parameter. `bindTo` does the same for several, in order: the old widget's
    /// parameters, so a swap keeps every binding and not just the first.
    func instantiate(_ component: SavedComponent, at origin: CGPoint, in skin: SkinDocument,
                     bindFirstTo first: Int? = nil, bindTo existing: [Int] = []) throws -> GeneratedComponent {
        let url = component.folder.appending(path: "component.json")
        guard let data = try? Data(contentsOf: url), let json = try? JSONParser.parse(data),
              let stored = json["entries"]?.arrayValue else { throw ComponentStoreError.damaged }
        let fm = FileManager.default

        // Artwork → studio/mine/<id>/…
        var table: [String: String] = [:]
        var assets: [String: Data] = [:]
        let assetsFolder = component.folder.appending(path: "assets", directoryHint: .isDirectory)
        for name in (try? fm.contentsOfDirectory(atPath: assetsFolder.path)) ?? [] where !name.hasPrefix(".") {
            let target = "studio/mine/\(component.id.prefix(8))/\(name)"
            assets[target] = try Data(contentsOf: assetsFolder.appending(path: name))
            table["assets/\(name)"] = target
        }

        // Parameters → the next free ones.
        let oldHandles = (json["parameters"]?.arrayValue ?? []).compactMap(\.stringValue)
        var fresh = skin.freeParameters(count: oldHandles.count)
        let wanted = existing.isEmpty ? (first.map { [$0] } ?? []) : existing
        for (i, index) in wanted.enumerated() where fresh.indices.contains(i) { fresh[i] = index }
        for (old, index) in zip(oldHandles, fresh) { table[old] = "Parameter \(index)" }

        // Shared definitions: reuse identical ones, add missing ones, and rename a definition
        // whose name is taken by a different one so existing widgets are never changed.
        let storedDefinitions = (json["definitions"]?.arrayValue ?? []).compactMap { pair -> (key: String, value: JSON)? in
            guard let key = pair["key"]?.stringValue, let value = pair["value"] else { return nil }
            // Saved before the fix: the studio menu overlay becomes the SDK's "menu overlay".
            if key == ComponentLibrary.legacyMenuOverlayKey {
                return (ComponentLibrary.menuOverlayKey, ComponentLibrary.overlayDefinition(menu: true, bipolar: false))
            }
            return (key, ComponentCapture.rewrite(value, using: table))
        }
        let existingDefinitions = skin.tui["pageData"].map(SkinScene.localDefinitions)?.mapValues(\.value) ?? [:]
        var finalDefinitions: [String: JSON] = existingDefinitions
        var renames: [String: String] = [:]
        if storedDefinitions.contains(where: { $0.key == ComponentLibrary.menuOverlayKey }) {
            renames[ComponentLibrary.legacyMenuOverlayKey] = ComponentLibrary.menuOverlayKey
        }
        var additions: [(key: String, value: JSON)] = []
        for (key, value) in storedDefinitions {
            // Every menu overlay lists the same choices: share the skin's own instead of adding a renamed copy.
            if key == ComponentLibrary.menuOverlayKey, existingDefinitions[key] != nil { continue }
            var name = key
            var attempt = 0
            while let taken = finalDefinitions[name], taken != value {
                attempt += 1
                name = attempt == 1 ? "\(key) ·\(component.id.prefix(4))" : "\(key) ·\(component.id.prefix(4)) \(attempt)"
            }
            if finalDefinitions[name] == nil {
                finalDefinitions[name] = value
                additions.append((name, value))
            }
            if name != key { renames[key] = name }
        }

        var entries = stored.map { ComponentCapture.rewrite(ComponentCapture.rewrite($0, using: table), using: renames) }
        let definitionPairs: [JSON] = additions.map { addition in
            .object(JSONObject(pairs: [
                ("key", .string(addition.key)),
                ("value", ComponentCapture.rewrite(addition.value, using: renames))
            ]))
        }
        for i in entries.indices {
            // Components saved before the fix carry the handle "Invalid" on the control, which hides it.
            if SkinDocument.isStudioControl(entries[i]["componentData"]?["type"]?.stringValue ?? ""),
               entries[i]["componentData"]?["data"]?["handleName"]?.stringValue == "Invalid" {
                entries[i].setValue(.string("Data"), at: [.key("componentData"), .key("data"), .key("handleName")])
            }
            if let rect = ComponentCapture.boundsRect(of: entries[i]) {
                ComponentCapture.setBounds(rect.offsetBy(dx: origin.x, dy: origin.y), on: &entries[i])
            }
        }
        let strings = (json["replacementStrings"]?.arrayValue ?? []).map { ComponentCapture.rewrite($0, using: table) }
        return GeneratedComponent(
            assets: assets, entries: entries, replacementStrings: strings, definitions: definitionPairs,
            bounds: CGRect(origin: origin, size: component.size))
    }

    // MARK: Thumbnail

    /// A small picture of the saved group, drawn from its artwork.
    func thumbnail(for component: SavedComponent, maxSize: CGSize = CGSize(width: 220, height: 140)) -> CGImage? {
        Self.thumbnail(of: component, maxSize: maxSize)
    }

    /// A thumbnail made earlier for exactly this component (same folder, name and size), if any.
    func cachedThumbnail(for component: SavedComponent) -> CGImage? {
        guard let hit = thumbnailCache[component.id], hit.component == component else { return nil }
        return hit.image
    }

    /// Thumbnail for a card: from the cache, or drawn off the main thread (it reads and decodes every picture).
    func loadThumbnail(for component: SavedComponent) async -> CGImage? {
        if let cached = cachedThumbnail(for: component) { return cached }
        guard let image = await Self.renderThumbnail(of: component) else { return nil }
        thumbnailCache[component.id] = (component, image)
        return image
    }

    @concurrent
    private static func renderThumbnail(of component: SavedComponent) async -> CGImage? {
        thumbnail(of: component, maxSize: CGSize(width: 220, height: 140))
    }

    nonisolated static func thumbnail(of component: SavedComponent, maxSize: CGSize) -> CGImage? {
        guard let data = try? Data(contentsOf: component.folder.appending(path: "component.json")),
              let json = try? JSONParser.parse(data), let entries = json["entries"]?.arrayValue,
              component.size.width > 0, component.size.height > 0 else { return nil }
        let scale = min(maxSize.width / component.size.width, maxSize.height / component.size.height, 1)
        let width = max(1, Int(component.size.width * scale)), height = max(1, Int(component.size.height * scale))

        var definitions: [String: JSON] = [:]
        for pair in json["definitions"]?.arrayValue ?? [] {
            if let key = pair["key"]?.stringValue, let value = pair["value"] { definitions[key] = value }
        }

        return AssetRenderer.render(width: width, height: height) { ctx in
            // Entries are drawn in top-left coordinates; flip once for Core Graphics.
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: scale, y: -scale)
            for entry in entries {
                Self.draw(entry, in: ComponentCapture.boundsRect(of: entry), folder: component.folder,
                          definitions: definitions, ctx: ctx, depth: 0)
            }
        }
    }

    /// Draw an entry's artwork; containers draw the entries of their shared definition inside their box.
    nonisolated private static func draw(_ entry: JSON, in rect: CGRect?, folder: URL, definitions: [String: JSON],
                             ctx: CGContext, depth: Int) {
        guard let rect else { return }
        if let type = ComponentCapture.typeName(of: entry), let definition = definitions[type], depth < 4 {
            for child in definition["componentsData"]?.arrayValue ?? [] {
                guard var local = ComponentCapture.boundsRect(of: child) else { continue }
                if child["bounds"]?["boundsType"]?.stringValue == "Proportional" {
                    local = CGRect(x: local.minX * rect.width, y: local.minY * rect.height,
                                   width: local.width * rect.width, height: local.height * rect.height)
                }
                draw(child, in: local.offsetBy(dx: rect.minX, dy: rect.minY), folder: folder,
                     definitions: definitions, ctx: ctx, depth: depth + 1)
            }
            return
        }
        if let image = primaryImage(of: entry, in: folder) {
            // The context is flipped, so draw the image upright inside the box.
            ctx.saveGState()
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
            ctx.restoreGState()
        } else {
            ctx.setStrokeColor(CGColor(gray: 0.5, alpha: 0.6))
            ctx.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
        }
    }

    /// The picture that best represents an entry: a film-strip frame, the "on" state, or the plain image.
    nonisolated private static func primaryImage(of entry: JSON, in folder: URL) -> CGImage? {
        guard let data = entry["componentData"]?["data"] else { return nil }
        for key in ["filmStrip", "image", "onImage", "thumbImage"] {
            guard let path = data[key]?.stringValue, !path.isEmpty,
                  let image = CGImage.decoded(at: folder.appending(path: path)) else { continue }
            if key == "filmStrip", let frames = data["numFrames"]?.intValue, frames > 1 {
                let h = image.height / frames
                return image.cropping(to: CGRect(x: 0, y: Int(Double(frames - 1) * 0.6) * h, width: image.width, height: h))
            }
            return image
        }
        return nil
    }
}

extension ComponentStore {
    /// The saved components under their kind, kinds in a fixed order.
    var groupedByKind: [(kind: String, items: [SavedComponent])] {
        let order = ["Knobs", "Bipolar knobs", "Menu knobs", "Faders", "Vertical sliders", "Horizontal sliders", "Toggles", "Buttons", "Buttons with text", "Radio buttons", "Combo boxes", "Overlays", "Displays", "Text", "Pictures", "Groups", "Other"]
        let byKind = Dictionary(grouping: components, by: \.kind)
        return order.compactMap { kind in byKind[kind].map { (kind, $0) } }
            + byKind.keys.filter { !order.contains($0) }.sorted().map { ($0, byKind[$0] ?? []) }
    }
}
