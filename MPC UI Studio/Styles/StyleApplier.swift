//
//  StyleApplier.swift
//  MPC UI Studio
//
//  Applies a style to pages of a skin: every slot control is replaced by the style's widget of
//  the same kind, bound to the same parameter, at the same place, with the same visibility rules
//  and captions. The page background and heading colour follow. Everything happens in one edit,
//  so it is one undo step.
//

import CoreGraphics
import Foundation

enum StyleApplier {

    /// Restyle `tabs` of `skin` (touch skins only). Writes the artwork into the skin folder.
    /// `mpeOriginals` holds the SDK's untouched MPE pictures, used when the skin no longer has them.
    @MainActor
    @discardableResult
    static func apply(_ style: LibraryStyle, toTabs tabs: [Int], in skin: SkinDocument,
                      components: ComponentStore, library: StyleLibrary, mpeOriginals: URL? = nil) throws -> StyleReport {
        guard skin.isEditable else { throw StyleError.readOnly }
        guard !skin.file.isDesktop else { throw StyleError.desktop }
        guard let pageData = skin.tui["pageData"] else { throw StyleError.nothing }

        let definitions = SkinScene.localDefinitions(pageData).mapValues(\.value)
        var report = StyleReport()
        var assets: [String: Data] = [:]
        var newDefinitions: [JSON] = []
        var newStrings: [String: JSON] = [:]
        let existingStrings = Set((pageData["replacementStrings"]?.arrayValue ?? []).compactMap { $0["key"]?.stringValue })
        var plans: [(tab: SkinTab, list: JSONPath, entries: [JSON])] = []

        for index in tabs where skin.tabs.indices.contains(index) {
            let tab = skin.tabs[index]
            let listPath = tab.rootPath + [.key("componentsData")]
            guard let entries = skin.tui.value(at: listPath)?.arrayValue else { continue }
            let (controls, skipped) = StyleClassifier.controls(on: tab, definitions: definitions, params: skin.params)
            report.skipped += skipped.map { "\(tab.name): \($0)" }

            var removed = Set<Int>()
            var inserts: [Int: [JSON]] = [:]
            for control in controls {
                guard let component = library.component(for: control.kind, in: style, store: components) else {
                    if !report.missing.contains(control.kind.label) { report.missing.append(control.kind.label) }
                    continue
                }
                // Centre the new widget on the old one; the widget keeps the parameter.
                let origin = CGPoint(x: control.rect.midX - component.size.width / 2, y: control.rect.midY - component.size.height / 2)
                var made = try components.instantiate(component, at: origin, in: skin, bindFirstTo: control.parameter)
                made.entries = made.entries.map { carryOver(from: entries[control.primary], to: $0) }
                if case .buttons = control.kind, !control.captions.isEmpty {
                    made.entries = setCaptions(control.captions, in: made.entries)
                }
                // The component brings sample choice names; the skin's own (or the parameter's) win.
                let handle = "Parameter \(control.parameter)"
                made.replacementStrings = []
                if !existingStrings.contains(handle), newStrings[handle] == nil, let p = skin.params.parameter(at: control.parameter), p.isChoice {
                    newStrings[handle] = .object(JSONObject(pairs: [("key", .string(handle)), ("value", .array(p.choices.map(JSON.string)))]))
                }
                assets.merge(made.assets) { current, _ in current }
                for definition in made.definitions where !newDefinitions.contains(where: { $0["key"]?.stringValue == definition["key"]?.stringValue }) {
                    newDefinitions.append(definition)
                }
                removed.formUnion(control.indices)
                inserts[control.insertAt] = made.entries
                report.restyled += 1
            }

            var result: [JSON] = []
            for (k, entry) in entries.enumerated() {
                if let new = inserts[k] { result += new }
                if removed.contains(k) { continue }
                result.append(entry.isHeadingLabel ? recoloured(entry, style) : entry)
            }
            plans.append((tab, listPath, result))
            report.pages += 1
        }
        guard report.restyled > 0 || report.pages > 0 else { throw StyleError.nothing }

        // The SDK's MPE page has artwork no style regenerates (panel, switches, fields). Tint it into the
        // style's palette, as copies, so both the off and the on state follow the style and undo still works.
        let restylesMPE = plans.contains { usesMPEWidgets($0.entries) }
        let mpeArt = restylesMPE ? tintedMPEArtwork(style, in: skin, originals: mpeOriginals, assets: &assets) : [:]

        // Artwork: the widgets' pictures and the page background.
        if let background = try? Data(contentsOf: style.backgroundImage) { assets[style.skinBackgroundPath] = background }
        try AssetWriter.write(assets, into: skin.folder)

        skin.beginGesture()
        skin.edit { tree in
            for plan in plans {
                tree.setValue(.array(plan.entries), at: plan.list)
                for state in ["focussed", "unfocussed"] {
                    let base: JSONPath = plan.tab.rootPath + [.key("backgroundData"), .key(state)]
                    tree.setValue(.string(style.backgroundARGB), at: base + [.key("colour")])
                    tree.setValue(.string(style.skinBackgroundPath), at: base + [.key("image")])
                }
            }
            if !newDefinitions.isEmpty {
                let container: JSONPath = [.key("pageData"), .key("componentDefinitions")]
                if tree.value(at: container) == nil {
                    tree.setValue(.object(JSONObject(pairs: [
                        ("version", .int(2)), ("importFiles", .array([])), ("localComponentDefinitions", .array([]))
                    ])), at: container)
                }
                let path = container + [.key("localComponentDefinitions")]
                var defs = tree.value(at: path)?.arrayValue ?? []
                for new in newDefinitions where !defs.contains(where: { $0["key"]?.stringValue == new["key"]?.stringValue }) { defs.append(new) }
                tree.setValue(.array(defs), at: path)
            }
            if !newStrings.isEmpty {
                let path: JSONPath = [.key("pageData"), .key("replacementStrings")]
                var strings = tree.value(at: path)?.arrayValue ?? []
                strings += newStrings.sorted { $0.key < $1.key }.map(\.value)
                tree.setValue(.array(strings), at: path)
            }
            // The MPE widgets' own parts (outlines, value text) live in their definitions.
            if restylesMPE { recolourMPEDefinitions(in: &tree, style) }
            // Last, so the page entries written above are re-pointed too.
            if !mpeArt.isEmpty { tree = replacingStrings(in: tree, with: mpeArt) }
        }
        skin.endGesture()
        return report
    }

    // MARK: MPE page artwork

    /// `mpe_panel.png` or an earlier tinted copy `studio/styles/<id>/mpe/mpe_panel.png`.
    private static func mpeOriginalName(_ value: String) -> String? {
        let name = (value as NSString).lastPathComponent
        guard name.hasPrefix("mpe_"), name.hasSuffix(".png") else { return nil }
        return value == name || value.hasPrefix("studio/styles/") ? name : nil
    }

    private static func collectStrings(_ json: JSON, into found: inout Set<String>) {
        switch json {
        case .string(let value): if mpeOriginalName(value) != nil { found.insert(value) }
        case .array(let items): items.forEach { collectStrings($0, into: &found) }
        case .object(let object): object.members.forEach { collectStrings($0.value, into: &found) }
        default: break
        }
    }

    private static func usesMPEWidgets(_ entries: [JSON]) -> Bool {
        var found = Set<String>()
        for entry in entries {
            if entry["componentData"]?["type"]?.stringValue?.hasPrefix("mpe") == true { return true }
            collectStrings(entry, into: &found)
        }
        return !found.isEmpty
    }

    /// Tinted copies of every `mpe_*.png` the skin uses (when a restyled page has MPE widgets):
    /// returns old path -> new path and adds the pictures to `assets`.
    @MainActor
    private static func tintedMPEArtwork(_ style: LibraryStyle, in skin: SkinDocument, originals: URL?,
                                         assets: inout [String: Data]) -> [String: String] {
        guard let pageData = skin.tui["pageData"] else { return [:] }
        var used = Set<String>()
        collectStrings(pageData, into: &used)
        let palette = mpePalette(style)
        var map: [String: String] = [:]
        for path in used {
            guard let name = mpeOriginalName(path) else { continue }
            // Tint from an untouched original (beside TUI.json, else the SDK's kept copy) so restyling twice
            // never compounds. Only when neither exists, tint the picture the page shows now.
            let sources = [skin.folder.appending(path: name), originals?.appending(path: name), skin.folder.appending(path: path)]
            guard let original = sources.lazy.compactMap({ $0.flatMap { try? Data(contentsOf: $0) } }).first,
                  let tinted = ArtworkTint.tinted(original, palette: palette) else { continue }
            let target = "studio/styles/\(style.id)/mpe/\(name)"
            assets[target] = tinted
            if path != target { map[path] = target }
        }
        return map
    }

    /// Fills from the card colour, the "on" state in the focus colour, icons in the heading colour.
    static func mpePalette(_ style: LibraryStyle) -> ArtworkTint.Palette {
        ArtworkTint.Palette.readable(fill: style.card, accents: [style.focusColour, style.valueColour, style.heading],
                                     inks: [style.heading, style.valueColour, style.nameColour])
    }

    /// The local `mpe*` definitions: focus outlines take the style's focus colour, visible text its value colour.
    private static func recolourMPEDefinitions(in tree: inout JSON, _ style: LibraryStyle) {
        let path: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")]
        guard var defs = tree.value(at: path)?.arrayValue else { return }
        let outline = "ff" + (style.focusColour ?? style.heading)
        let text = "ff" + (style.valueColour ?? style.heading)
        func recolour(_ json: JSON, key: String?) -> JSON {
            switch json {
            case .string(let value) where key == "outlineColour" && value.count == 8 && !value.hasPrefix("00"):
                return .string(outline)
            case .array(let items):
                return .array(items.map { recolour($0, key: nil) })
            case .object(var object):
                for i in object.members.indices {
                    let name = object.members[i].key
                    if name == "textStyle", case .object(var textStyle) = object.members[i].value,
                       let c = textStyle.members.firstIndex(where: { $0.key == "colour" }),
                       let value = textStyle.members[c].value.stringValue, value.count == 8, !value.hasPrefix("00") {
                        textStyle.members[c].value = .string(text)
                        object.members[i].value = .object(textStyle)
                    }
                    object.members[i].value = recolour(object.members[i].value, key: name)
                }
                return .object(object)
            default:
                return json
            }
        }
        var changed = false
        for i in defs.indices where defs[i]["key"]?.stringValue?.hasPrefix("mpe") == true {
            defs[i] = recolour(defs[i], key: nil)
            changed = true
        }
        if changed { tree.setValue(.array(defs), at: path) }
    }

    private static func replacingStrings(in json: JSON, with map: [String: String]) -> JSON {
        switch json {
        case .string(let value): return map[value].map(JSON.string) ?? json
        case .array(let items): return .array(items.map { replacingStrings(in: $0, with: map) })
        case .object(var object):
            for i in object.members.indices { object.members[i].value = replacingStrings(in: object.members[i].value, with: map) }
            return .object(object)
        default: return json
        }
    }

    // MARK: Pieces

    /// The new entry takes over the old one's visibility rules (a control that shows only when
    /// another is on keeps doing so).
    private static func carryOver(from old: JSON, to entry: JSON) -> JSON {
        var entry = entry
        if let when = old["bounds"]?["whenVisible"]?.stringValue {
            entry.setValue(.string(when), at: [.key("bounds"), .key("whenVisible")])
        }
        if let handles = old["bounds"]?["additionalInvalidatingHandles"] {
            entry.setValue(.int(2), at: [.key("bounds"), .key("version")])
            entry.setValue(handles, at: [.key("bounds"), .key("additionalInvalidatingHandles")])
        }
        return entry
    }

    /// Write the button captions into the caption labels, left to right.
    private static func setCaptions(_ captions: [String], in entries: [JSON]) -> [JSON] {
        let labels = entries.enumerated().filter {
            $0.element["componentData"]?["type"]?.stringValue == "Label" && $0.element["componentData"]?["data"]?["text"] != nil
        }.sorted {
            (ComponentCapture.boundsRect(of: $0.element)?.minX ?? 0) < (ComponentCapture.boundsRect(of: $1.element)?.minX ?? 0)
        }
        var result = entries
        for (position, label) in labels.enumerated() where position < captions.count {
            result[label.offset].setValue(.string(captions[position]), at: [.key("componentData"), .key("data"), .key("text")])
        }
        return result
    }

    /// A fixed heading takes the style's heading colour and font.
    private static func recoloured(_ entry: JSON, _ style: LibraryStyle) -> JSON {
        var entry = entry
        let base: JSONPath = [.key("componentData"), .key("data"), .key("textStyle")]
        entry.setValue(.string(style.headingARGB), at: base + [.key("colour")])
        if entry.value(at: base + [.key("font"), .key("name")])?.stringValue != style.font {
            entry.setValue(.string(style.font), at: base + [.key("font"), .key("name")])
            entry.setValue(.string("Regular"), at: base + [.key("font"), .key("style")])
        }
        return entry
    }
}

private extension JSON {
    /// A top-level label that is just text (not a value read-out): it has fixed text of its own.
    var isHeadingLabel: Bool {
        self["componentData"]?["type"]?.stringValue == "Label"
            && self["componentData"]?["data"]?["text"]?.stringValue?.isEmpty == false
            && self["componentData"]?["data"]?["textStyle"] != nil
    }
}
