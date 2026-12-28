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
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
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
    /// top-level entry (keeping its paint-order slot).
    func addComponent(_ component: GeneratedComponent, replacing nodeID: String? = nil) {
        guard let tab = currentTab, isEditable else { return }
        let listPath = tab.rootPath + [.key("componentsData")]
        // Replacing a component removes all of its entries, and the new ones go where the first one was.
        let replacedIndices: [Int] = {
            guard let nodeID, let node = node(id: nodeID), node.depth == 0 else { return [] }
            return ([node] + companions(of: node)).compactMap { if case .index(let i)? = $0.path.last { i } else { nil } }
        }()
        var inserted: [Int] = []

        edit { tree in
            guard var list = tree.value(at: listPath)?.arrayValue else { return }
            var at = list.count
            if let first = replacedIndices.min() {
                for index in replacedIndices.sorted(by: >) where list.indices.contains(index) { list.remove(at: index) }
                at = first
            }
            for (offset, entry) in component.entries.enumerated() {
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
