//
//  SkinDocument+Library.swift
//  MPC UI Studio
//
//  Inserting and swapping generated library components, and the image cache
//  the canvas draws from.
//

import CoreGraphics
import Foundation
import ImageIO

// MARK: - Image cache

/// Loads skin PNGs once and crops film-strip frames on demand.
final class ImageCache {
    private var images: [URL: CGImage] = [:]
    private var misses: Set<URL> = []

    func image(at url: URL) -> CGImage? {
        if let hit = images[url] { return hit }
        if misses.contains(url) { return nil }
        guard let image = CGImage.decoded(at: url) else {
            misses.insert(url)
            return nil
        }
        images[url] = image
        return image
    }

    /// One frame of a vertical film strip (frame 0 at the top).
    func frame(at url: URL, index: Int, count: Int) -> CGImage? {
        guard count > 0, let strip = image(at: url) else { return nil }
        let height = strip.height / count
        guard height > 0 else { return nil }
        let i = max(0, min(count - 1, index))
        return strip.cropping(to: CGRect(x: 0, y: i * height, width: strip.width, height: height))
    }

    func invalidate() {
        images.removeAll()
        misses.removeAll()
    }
}

// MARK: - Writing assets

enum AssetWriter {
    /// Write generated PNGs into the skin folder, creating subfolders as needed.
    static func write(_ assets: [String: Data], into folder: URL) throws {
        let fm = FileManager.default
        for (relative, data) in assets {
            let url = folder.appending(path: relative)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - Inserting components

extension SkinDocument {

    /// Insert a generated component into the current tab, or replace an existing
    /// top-level entry and its companions (keeping its paint-order slot).
    func addComponent(_ component: GeneratedComponent, replacing nodeID: String? = nil) {
        let old = nodeID.flatMap { node(id: $0) }.flatMap { $0.depth == 0 ? [$0] + companions(of: $0) : nil } ?? []
        addComponent(component, replacingEntries: old)
    }

    /// Remove exactly the top-level entries `old`, then insert the component where the first of them was, as one
    /// undo step. Returns false, changing nothing, when any of them is no longer where it was (the page changed
    /// since they were picked), so a late swap can never take away the wrong entries.
    @discardableResult
    func addComponent(_ component: GeneratedComponent, replacingEntries old: [SceneNode]) -> Bool {
        guard let tab = currentTab, isEditable else { return false }
        let listPath = tab.rootPath + [.key("componentsData")]
        var replacedIndices: [Int] = []
        for entry in old {
            guard entry.depth == 0, let now = node(id: entry.id), now.path == entry.path, now.type == entry.type,
                  now.rect == entry.rect, case .index(let i)? = now.path.last else { return false }
            replacedIndices.append(i)
        }
        replacedIndices = Array(Set(replacedIndices))
        var inserted: [Int] = []
        // A new item (not a swap) goes in the viewed state only, when the page bar asks for that.
        let entries = old.isEmpty ? applyingViewedState(to: component.entries) : component.entries

        edit { tree in
            guard var list = tree.value(at: listPath)?.arrayValue else { return }
            var at = list.count
            if let first = replacedIndices.min() {
                for index in replacedIndices.sorted(by: >) where list.indices.contains(index) { list.remove(at: index) }
                at = first
            }
            for (offset, entry) in entries.enumerated() {
                list.insert(entry, at: at + offset)
                inserted.append(at + offset)
            }
            tree.setValue(.array(list), at: listPath)

            // Shared definitions used by the inserted widgets (never overwrites an existing key).
            if !component.definitions.isEmpty {
                let container: JSONPath = [.key("pageData"), .key("componentDefinitions")]
                if tree.value(at: container) == nil {
                    tree.setValue(.object(JSONObject(pairs: [
                        ("version", .int(2)), ("importFiles", .array([])), ("localComponentDefinitions", .array([]))
                    ])), at: container)
                }
                let path = container + [.key("localComponentDefinitions")]
                var defs = tree.value(at: path)?.arrayValue ?? []
                for new in component.definitions where !defs.contains(where: { $0["key"]?.stringValue == new["key"]?.stringValue }) {
                    defs.append(new)
                }
                tree.setValue(.array(defs), at: path)
            }

            // Radio groups keep their full names on the data wheel via replacementStrings.
            if !component.replacementStrings.isEmpty {
                let path: JSONPath = [.key("pageData"), .key("replacementStrings")]
                var strings = tree.value(at: path)?.arrayValue ?? []
                for new in component.replacementStrings {
                    strings.removeAll { $0["key"]?.stringValue == new["key"]?.stringValue }
                    strings.append(new)
                }
                tree.setValue(.array(strings), at: path)
            }
        }
        selection = Set(inserted.map { "t\(tab.index)/\($0)" })
        return true
    }

    /// Overwrite existing entries in place (same count, same order) as one undo step.
    func replaceEntries(_ replacements: [(path: JSONPath, entry: JSON)]) {
        edit { tree in
            for item in replacements { tree.setValue(item.entry, at: item.path) }
        }
    }

    /// The lowest parameter index not yet bound on the current tab.
    func nextFreeParameter() -> Int { freeParameters(count: 1).first ?? 0 }

    /// The lowest `count` parameter indices not yet bound on the current tab.
    func freeParameters(count: Int) -> [Int] {
        let used = Set((currentTab?.nodes ?? []).compactMap { $0.handle }.compactMap(ParameterTable.parameterIndex(of:)))
        let limit = max(params.parameters.count, 64) + count
        return Array((0..<limit).lazy.filter { !used.contains($0) }.prefix(count))
    }

    /// `count` parameters not yet bound on the current tab, on/off parameters first (a two-way choice counts),
    /// then any other free ones, each group in index order.
    func freeParameters(count: Int, preferringOnOff: Bool) -> [Int] {
        guard preferringOnOff else { return freeParameters(count: count) }
        let free = freeParameters(count: max(params.parameters.count, 64) + count)
        let onOff = free.filter { params.parameter(at: $0)?.isOnOff == true }
        let rest = free.filter { params.parameter(at: $0)?.isOnOff != true }
        return Array((onOff + rest).prefix(count))
    }

    /// What recolouring the whole skin to `theme` would change.
    func recolourPreview(to theme: Theme) -> SkinRecolour.Result { SkinRecolour.recoloured(tui, to: theme) }

    /// Recolour every colour in the skin by role. One undo step.
    @discardableResult
    func recolour(to theme: Theme) -> Int {
        let result = SkinRecolour.recoloured(tui, to: theme)
        guard result.total > 0, isEditable else { return 0 }
        edit { tree in tree = result.json }
        return result.total
    }

    /// Set the tab background colour and image.
    func setTabBackground(colour: String, image: String, tab: SkinTab) {
        edit { tree in
            for state in ["focussed", "unfocussed"] {
                let base: JSONPath = tab.rootPath + [.key("backgroundData"), .key(state)]
                tree.setValue(.string(colour), at: base + [.key("colour")])
                tree.setValue(.string(image), at: base + [.key("image")])
            }
        }
    }
}

extension LibraryOptions {
    /// Bind a new `item` to the first free parameters of the page: one for most items; for a button bank one per
    /// button, on/off parameters first.
    mutating func bindFreeParameters(for item: LibraryItem, in skin: SkinDocument) {
        if item.id == ComponentLibrary.radioBankID {
            // A free choice of four first, then of three or two; else the next free parameter.
            let free = skin.freeParameters(count: max(skin.params.parameters.count, 64))
            let choices = { (n: Int) in free.first { skin.params.parameter(at: $0)?.choices.count == n } }
            parameter = choices(4) ?? choices(3) ?? choices(2) ?? free.first
            return
        }
        guard item.parameterCount > 1 else {
            parameter = skin.nextFreeParameter()
            return
        }
        let free = skin.freeParameters(count: item.parameterCount, preferringOnOff: true)
        parameter = free.first
        moreParameters = Array(free.dropFirst())
    }
}
