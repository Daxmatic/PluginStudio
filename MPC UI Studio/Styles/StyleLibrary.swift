//
//  StyleLibrary.swift
//  MPC UI Studio
//
//  Styles: a complete look (page background, colours, and a knob, bipolar knob, menu knob,
//  fader, toggle and 2/3/4-way buttons) that can be applied to one page or the whole layout.
//  Nothing about the wiring changes: every control keeps its parameter, its position, its
//  visibility rules and its captions. Only the artwork and the page colours are replaced.
//
//  A style lives in Application Support/Plugin Studio/Styles/<id>/ (style.json + background.png).
//  Its widgets are ordinary My Components named "<Style title> - <Kind>", so you can edit them
//  like any other component. tools/export_library.py writes both from the style library.
//

import CoreGraphics
import Foundation
import Observation

// MARK: - Style

nonisolated struct LibraryStyle: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    /// "rrggbb"
    var background: String
    var card: String
    var heading: String
    var font: String
    var folder: URL
    /// Optional palette entries ("rrggbb") that style.json may carry: parameter name, value and focus colours.
    var nameColour: String? = nil
    var valueColour: String? = nil
    var focusColour: String? = nil

    var backgroundImage: URL { folder.appending(path: "background.png") }
    /// Where the page background is copied to inside a skin.
    var skinBackgroundPath: String { "studio/styles/\(id)/background.png" }
    var backgroundARGB: String { "ff" + background }
    var headingARGB: String { "ff" + heading }
}

// MARK: - A theme from a style's colours

nonisolated extension Theme {
    /// The style's palette as a theme, so generated widgets (the combobox) match it.
    static func from(_ style: LibraryStyle) -> Theme {
        func colour(_ hex: String?, _ fallback: UInt32) -> RGBA {
            RGBA(hex.flatMap { UInt32($0.suffix(6), radix: 16) } ?? fallback)
        }
        let page = colour(style.background, 0x222222), panel = colour(style.card, 0x333333)
        let text = colour(style.valueColour ?? style.heading, 0xffffff)
        let muted = colour(style.nameColour ?? style.heading, 0xcccccc)
        let isDark = page.luminance < 0.35
        let ink = isDark ? RGBA(0xFFFFFF) : RGBA(0x000000)
        let edge = panel.mixed(with: ink, 0.28)
        return Theme(
            id: "style-\(style.id)", name: style.title, tagline: "From the \(style.title) style", isDark: isDark,
            page: page, panel: panel, panelEdge: edge, track: panel.mixed(with: RGBA(0x000000), isDark ? 0.35 : 0.14),
            accent: colour(style.focusColour, 0xE2552B), text: text, textMuted: muted,
            capTop: panel.mixed(with: RGBA(0xFFFFFF), 0.3), capBottom: panel.mixed(with: RGBA(0x000000), 0.25), capEdge: edge,
            pointer: text, shadow: RGBA(0x000000, alpha: 0.28))
    }
}

// MARK: - Kinds of control a style supplies

nonisolated enum StyleKind: Hashable, Sendable {
    case knob, bipolarKnob, menuKnob, fader, toggle
    /// The combobox with a stepping slider below it (generated from the style's colours).
    case combobox
    /// A group of 2, 3 or 4 buttons.
    case buttons(Int)

    var label: String {
        switch self {
        case .knob: "Knob"
        case .bipolarKnob: "Bipolar Knob"
        case .menuKnob: "Menu Knob"
        case .fader: "Fader"
        case .toggle: "Toggle"
        case .combobox: "Combobox"
        case .buttons(let n): "\(n)-way Buttons"
        }
    }

    static let all: [StyleKind] = [.knob, .bipolarKnob, .menuKnob, .fader, .toggle, .combobox, .buttons(2), .buttons(3), .buttons(4)]
}

// MARK: - Store

@Observable
final class StyleLibrary {
    private(set) var styles: [LibraryStyle] = []
    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? AppSupport.directory.appending(path: "Styles", directoryHint: .isDirectory)
        reload()
    }

    func reload() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        styles = folders.compactMap { Self.load($0) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func load(_ folder: URL) -> LibraryStyle? {
        guard let data = try? Data(contentsOf: folder.appending(path: "style.json")),
              let json = try? JSONParser.parse(data),
              let title = json["title"]?.stringValue, let background = json["background"]?.stringValue,
              FileManager.default.fileExists(atPath: folder.appending(path: "background.png").path) else { return nil }
        return LibraryStyle(id: json["id"]?.stringValue ?? folder.lastPathComponent, title: title, background: background,
                            card: json["card"]?.stringValue ?? background,
                            heading: json["heading"]?.stringValue ?? "ffffff",
                            font: json["font"]?.stringValue ?? "Titillium Web", folder: folder,
                            nameColour: json["name"]?.stringValue, valueColour: json["value"]?.stringValue,
                            focusColour: json["focus"]?.stringValue)
    }

    /// The saved component that is this style's widget of `kind`.
    func component(for kind: StyleKind, in style: LibraryStyle, store: ComponentStore) -> SavedComponent? {
        let name = "\(style.title) - \(kind.label)"
        return store.components.first { $0.name == name }
    }
}

// MARK: - Applying a style

nonisolated struct StyleReport: Equatable, Sendable {
    var restyled = 0
    var pages = 0
    /// Controls left alone, with the reason.
    var skipped: [String] = []
    /// Style widgets that are missing from My Components.
    var missing: [String] = []

    var summary: String {
        var text = "Restyled \(restyled) control\(restyled == 1 ? "" : "s") on \(pages) page\(pages == 1 ? "" : "s")"
        if !skipped.isEmpty { text += "; left \(skipped.count) alone (\(skipped.prefix(3).joined(separator: ", "))\(skipped.count > 3 ? ", …" : ""))" }
        if !missing.isEmpty { text += "; missing: \(missing.joined(separator: ", "))" }
        return text
    }
}

enum StyleError: LocalizedError {
    case readOnly, desktop, nothing

    var errorDescription: String? {
        switch self {
        case .readOnly: "This skin is read-only. Take over the generated UI first (Build screen), then apply a style."
        case .desktop: "Styles are for the MPC touch screen (TUI.json), not the desktop layouts."
        case .nothing: "Nothing to restyle on this page."
        }
    }
}

/// One control found on a page: what it is, which parameter it reads, and which entries make it up.
nonisolated struct FoundControl {
    var name: String
    var kind: StyleKind
    var parameter: Int
    var rect: CGRect
    /// Top-level entry indexes that belong to it (the component, and for button groups their captions and hit areas).
    var indices: [Int]
    /// The component's own entry (its bounds carry the visibility rules), and where the new widget goes in paint order.
    var primary: Int
    var insertAt: Int
    /// Caption texts the old group showed, left to right.
    var captions: [String]
}

nonisolated enum StyleClassifier {

    /// What a shared component definition is, judged by what is inside it.
    static func classify(_ definition: JSON) -> (kind: StyleKind, captions: [String])? {
        let children = definition["componentsData"]?.arrayValue ?? []
        var buttonGroup = 0, hasButton = false, hasSlider = false, hasKnob = false, isFader = false
        var captions: [(x: CGFloat, text: String)] = []
        for child in children {
            let data = child["componentData"]?["data"]
            switch child["componentData"]?["type"]?.stringValue {
            case "Button":
                hasButton = true
                buttonGroup = max(buttonGroup, data?["numButtonsInGroup"]?.intValue ?? 1)
            case "Slider": hasSlider = true
            case "Knob":
                if let drag = data?["dragOrientation"]?.stringValue, !drag.isEmpty { isFader = true } else { hasKnob = true }
            case "Label":
                if let text = data?["text"]?.stringValue, !text.isEmpty {
                    captions.append((ComponentCapture.boundsRect(of: child)?.minX ?? 0, text))
                }
            default: break
            }
        }
        let overlay = (definition["actions"]?.arrayValue ?? [])
            .compactMap { $0["additionalData"]?.stringValue }.first { !$0.isEmpty }?.lowercased() ?? ""
        let texts = captions.sorted { $0.x < $1.x }.map(\.text)
        if buttonGroup >= 2 { return (2...4).contains(buttonGroup) ? (.buttons(buttonGroup), texts) : nil }
        if hasButton { return (.toggle, []) }
        if hasSlider || isFader { return (.fader, []) }
        if hasKnob {
            if overlay.contains("menu") { return (.menuKnob, []) }
            return (overlay.contains("bipolar") ? .bipolarKnob : .knob, [])
        }
        return nil
    }

    /// Controls on one tab: top-level components (slots) that read a parameter, with the loose
    /// captions and hit areas that sit on top of a button group.
    @MainActor
    static func controls(on tab: SkinTab, definitions: [String: JSON], params: ParameterTable) -> (found: [FoundControl], skipped: [String]) {
        let top = tab.nodes.filter { $0.depth == 0 }
        func index(of node: SceneNode) -> Int? { if case .index(let i)? = node.path.last { return i } else { return nil } }

        var found: [FoundControl] = []
        var skipped: [String] = []
        var claimed = Set<Int>()

        for node in top where node.isContainer && !node.isImported {
            guard let k = index(of: node), let definition = definitions[node.type] else { continue }
            guard let handle = node.handle, let parameter = ParameterTable.parameterIndex(of: handle) else { continue }
            // Only the standard slot card (278 x 107) is restyled. Panels and controls of other sizes
            // (an MPE panel, a hand-placed knob) would break if a slot card were put in their place.
            guard abs(node.rect.width - 278) <= 12, abs(node.rect.height - 107) <= 12 else { skipped.append(node.name); continue }
            var indices = [k]
            var kind: StyleKind
            var captions: [String]
            if node.type.hasPrefix("studio combobox") {
                // A combobox is the field plus a groove and a slider on the same parameter, laid over it.
                kind = .combobox
                captions = []
                for other in top where !other.isContainer && other.id != node.id {
                    guard let j = index(of: other), node.rect.insetBy(dx: -6, dy: -6).contains(other.rect) else { continue }
                    if (other.type == "Image" && other.handle == nil) || (other.type == "Slider" && other.handle == handle) { indices.append(j) }
                }
            } else {
                guard let result = classify(definition) else { skipped.append(node.name); continue }
                kind = result.kind
                captions = result.captions
            }
            if case .buttons = kind {
                // Captions and tap areas drawn on top of the group are separate top-level entries.
                var loose: [(x: CGFloat, text: String?)] = []
                for other in top where !other.isContainer && other.handle == handle && other.rect.intersects(node.rect)
                    && (other.type == "Button" || other.type == "Label") {
                    guard let j = index(of: other), j != k else { continue }
                    indices.append(j)
                    if other.type == "Label", let text = other.data["text"]?.stringValue { loose.append((other.rect.minX, text)) }
                }
                let sorted = loose.sorted { $0.x < $1.x }.compactMap(\.text)
                if !sorted.isEmpty { captions = sorted }
            }

            // The parameter decides what fits: a choice that cannot be shown in 2 to 4 short captions becomes a menu knob.
            if let p = params.parameter(at: parameter), p.isChoice {
                switch kind {
                case .buttons:
                    if case .fits(let labels) = RadioLabelRule.evaluate(choices: p.choices).outcome {
                        kind = .buttons(p.choices.count)
                        if captions.count != labels.count { captions = labels }
                    } else {
                        kind = .menuKnob
                        captions = []
                    }
                default: break
                }
            }
            guard !indices.contains(where: claimed.contains) else { continue }
            claimed.formUnion(indices)
            found.append(FoundControl(name: node.name, kind: kind, parameter: parameter, rect: node.rect, indices: indices,
                                      primary: k, insertAt: indices.min() ?? k, captions: captions))
        }

        // Anything else bound to a parameter (a loose knob, slider or button) is not a slot widget.
        for node in top where !node.isContainer && !node.isImported && node.handle != nil {
            guard let k = index(of: node), !claimed.contains(k) else { continue }
            if ["Knob", "Slider", "Button", "GuiKnob"].contains(node.type), node.rect.width > 120 || node.rect.height > 60 {
                skipped.append(node.name)
            }
        }
        return (found, skipped)
    }
}
