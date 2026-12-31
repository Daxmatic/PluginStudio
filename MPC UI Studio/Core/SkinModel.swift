//
//  SkinModel.swift
//  MPC UI Studio
//
//  A read model derived from TUI.json.  The JSON tree stays the single source
//  of truth (so nothing the app doesn't understand is ever lost); this file
//  flattens it into positioned nodes for the canvas, layers and inspector.
//

import SwiftUI

// MARK: - Screen geometry (MPC Live / X, from docs/ui-reference.md §1.4)

nonisolated enum MPCScreen {
    static let size = CGSize(width: 1280, height: 800)
    /// A tab's content area: 1280 x 628, starting 110 px from the top.
    static let tabArea = CGRect(x: 0, y: 0, width: 1280, height: 628)
    static let tabTopInset: CGFloat = 110
    /// The hardware Q-Link sidebar can cover the right edge from roughly here.
    static let qlinkSidebarX: CGFloat = 1025
}

// MARK: - Colour and rectangle helpers

nonisolated enum ARGB {
    /// "AARRGGBB" → Color. "0" and "" are fully transparent.
    static func color(_ hex: String?) -> Color {
        guard let hex, hex != "0", !hex.isEmpty, let value = UInt32(hex, radix: 16), hex.count == 8 else { return .clear }
        let a = Double((value >> 24) & 0xFF) / 255
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    static func hex(_ color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "%02x%02x%02x%02x", byte(ns.alphaComponent), byte(ns.redComponent),
                      byte(ns.greenComponent), byte(ns.blueComponent))
    }
}

nonisolated enum RectString {
    /// "x y w h" — separators may be space, comma, semicolon, tab or newline.
    static func parse(_ text: String) -> CGRect? {
        let parts = text.split(whereSeparator: { " ,;\t\n".contains($0) }).compactMap { Double($0) }
        guard parts.count == 4 else { return nil }
        return CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }

    static func format(_ rect: CGRect) -> String {
        func n(_ v: CGFloat) -> String {
            let r = (Double(v) * 100).rounded() / 100
            return r == r.rounded() ? String(Int(r)) : String(r)
        }
        return "\(n(rect.minX)) \(n(rect.minY)) \(n(rect.width)) \(n(rect.height))"
    }
}

// MARK: - Scene nodes

struct SceneNode: Identifiable {
    let id: String
    /// Path to this `componentsData` entry inside TUI.json.
    let path: JSONPath
    let name: String
    let type: String
    /// Position in tab coordinates (0,0 = top-left of the 1280 x 628 tab area).
    let rect: CGRect
    let depth: Int
    /// Non-nil when this node lives inside a reusable component definition, so
    /// editing it changes every place that definition is used.
    let sharedDefinition: String?
    /// True for nodes that reference a reusable component (they have children).
    let isContainer: Bool
    /// The parameter handle this node resolves to, e.g. "Parameter 4".
    let handle: String?
    let boundsKind: String
    let data: JSON
    let whenVisible: String
    /// True when `type` is defined in a file this skin imports (`importFiles`), such as the
    /// shared knob and menu overlays. Those definitions are read-only here.
    var isImported: Bool = false

    /// One of the colour-by-group outlines the studio writes behind the cards; it is not edited by hand.
    var isGroupOutline: Bool { type == "Focus" && name.hasPrefix(GroupOutline.namePrefix) }

    var category: WidgetCategory {
        if isImported { return type.lowercased().contains("overlay") ? .overlay : .container }
        return WidgetCategory.of(type: type, isContainer: isContainer)
    }
}

enum WidgetCategory: String, CaseIterable {
    case knob, slider, button, label, image, overlay, display, container, other

    var symbol: String {
        switch self {
        case .knob: "dial.medium"
        case .slider: "slider.horizontal.3"
        case .button: "button.horizontal"
        case .label: "textformat"
        case .image: "photo"
        case .overlay: "square.on.square"
        case .display: "waveform.path.ecg"
        case .container: "rectangle.3.group"
        case .other: "questionmark.square.dashed"
        }
    }

    static func of(type: String, isContainer: Bool) -> WidgetCategory {
        if isContainer { return .container }
        switch type {
        case "Knob", "GuiKnob": return .knob
        case "Slider", "EditNumberSlider": return .slider
        case "Button", "GuiButton": return .button
        case "Label": return .label
        case "Image", "Focus", "Separator", "Decorator": return .image
        case "KnobOverlay", "MenuOverlay", "NumericOverlay", "TextEditOverlay", "EnvelopeOverlay": return .overlay
        case "Envelope", "XYPad", "Meter", "Plotter", "HaloDisplay", "Indicator", "Path", "ComboBox", "GuiComboBox": return .display
        default: return .other
        }
    }
}

struct SkinTab: Identifiable {
    /// The smallest Q-Link row (dashed group) that contains the centre of `rect`, if any.
    func row(containing rect: CGRect) -> CGRect? {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        return qlinkBounds.filter { $0.contains(centre) }.min { $0.width * $0.height < $1.width * $1.height }
    }

    var id: Int { index }
    let index: Int
    let name: String
    let fnKeyIndex: Int
    let fnKeySubIndex: Int
    let version: Int
    let tabPath: JSONPath
    /// Path to the component definition holding this tab's `componentsData`.
    let rootPath: JSONPath
    let backgroundColour: String?
    let backgroundImage: String?
    let qlinkBounds: [CGRect]
    let nodes: [SceneNode]
    /// The design area in the tab's own pixels: 1280 × 628 on the MPC, `initialSize` on the desktop.
    var canvas: CGRect = MPCScreen.tabArea
    /// Desktop layouts multiply the design size by this to get the window size.
    var scale: Double = 1
}

/// The scripted-UI files a skin folder can hold. They share one format.
enum SkinFileKind: String, CaseIterable, Identifiable {
    case touch = "TUI.json"
    case desktop = "GUI.json"
    case popout = "GUI-Popout.json"
    case programEdit = "GUI-ProgramEdit.json"

    var id: String { rawValue }
    var isDesktop: Bool { self != .touch }

    var title: String {
        switch self {
        case .touch: "MPC touch screen"
        case .desktop: "Desktop (shared)"
        case .popout: "Desktop plugin window"
        case .programEdit: "Desktop Program Edit"
        }
    }

    var symbol: String {
        switch self {
        case .touch: "hand.tap"
        case .desktop: "macwindow"
        case .popout: "macwindow.on.rectangle"
        case .programEdit: "slider.horizontal.below.rectangle"
        }
    }

    /// Design size (in design pixels) for a new layout, drawn at 2x and shown at `defaultScale`.
    /// Program Edit panels are 718 high at 0.5 (359 on screen, see docs/desktop-gui.md).
    var defaultSize: CGSize {
        self == .programEdit ? CGSize(width: 1400, height: 718) : CGSize(width: 1400, height: 700)
    }
    var defaultScale: Double { 0.5 }

    /// The desktop layouts a project can add.
    static var desktopKinds: [SkinFileKind] { [.desktop, .popout, .programEdit] }

    /// Which of these files exist in `folder`.
    static func existing(in folder: URL) -> [SkinFileKind] {
        allCases.filter { FileManager.default.fileExists(atPath: folder.appending(path: $0.rawValue).path) }
    }
}

// MARK: - Scene builder

nonisolated enum SkinScene {

    /// Names of the built-in widgets (docs/ui-reference.md §6).
    static let builtInTypes: Set<String> = [
        "Slider", "Knob", "Label", "Button", "Focus", "Image", "Separator", "ComboBox",
        "KnobOverlay", "MenuOverlay", "NumericOverlay", "TextEditOverlay", "EnvelopeOverlay",
        "Envelope", "XYPad", "Meter", "Plotter", "HaloDisplay", "Indicator", "Path",
        // Desktop-only widgets (docs/desktop-gui.md).
        "GuiKnob", "GuiButton", "GuiComboBox", "EditNumberSlider", "Decorator"
    ]

    /// Definition keys provided by the files listed in `importFiles`, which are resolved
    /// relative to the skin folder. Missing or unreadable files are skipped.
    static func importedKeys(in root: JSON, folder: URL) -> Set<String> {
        var keys: Set<String> = []
        let files = root["pageData"]?["componentDefinitions"]?["importFiles"]?.arrayValue ?? []
        for file in files {
            // `appending` is explicit about the folder; URL(fileURLWithPath:relativeTo:) resolves next to a folder URL
            // that has no trailing slash.
            guard let path = file.stringValue,
                  let data = try? Data(contentsOf: path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appending(path: path)),
                  let json = try? JSONParser.parse(data) else { continue }
            for entry in json["componentDefinitions"]?["localComponentDefinitions"]?.arrayValue ?? [] {
                if let key = entry["key"]?.stringValue { keys.insert(key) }
            }
        }
        return keys
    }

    static func tabs(from root: JSON, imported: Set<String> = []) -> [SkinTab] {
        guard let pageData = root["pageData"] else { return [] }
        let definitions = localDefinitions(pageData)
        let tabsJSON = pageData["tabs"]?.arrayValue ?? []
        var result: [SkinTab] = []

        for (index, tab) in tabsJSON.enumerated() {
            let tabPath: JSONPath = [.key("pageData"), .key("tabs"), .index(index)]
            let version = tab["version"]?.intValue ?? 1

            // Resolve the tab's root component definition.
            let rootPath: JSONPath
            let rootJSON: JSON?
            if let inline = tab["componentDefinition"] {
                rootPath = tabPath + [.key("componentDefinition")]
                rootJSON = inline
            } else if let name = tab["componentName"]?.stringValue, let def = definitions[name] {
                rootPath = def.path
                rootJSON = def.value
            } else {
                rootPath = tabPath
                rootJSON = nil
            }

            // Desktop tabs (version 3) carry their own design size; touch tabs are always 1280 x 628.
            let canvas = tab["initialSize"]?.stringValue.flatMap(RectString.parse).map { CGRect(origin: .zero, size: $0.size) } ?? MPCScreen.tabArea
            var builder = Builder(definitions: definitions, imported: imported)
            if let rootJSON {
                builder.walk(defPath: rootPath, def: rootJSON, origin: .zero, size: canvas.size,
                             depth: 0, shared: tab["componentName"]?.stringValue, idPrefix: "t\(index)", visited: [])
            }

            let bg = rootJSON?["backgroundData"]?["unfocussed"]
            result.append(SkinTab(
                index: index,
                name: tab["tabName"]?.stringValue ?? "Tab \(index + 1)",
                fnKeyIndex: tab["fnKeyIndex"]?.intValue ?? 0,
                fnKeySubIndex: tab["fnKeySubIndex"]?.intValue ?? 0,
                version: version,
                tabPath: tabPath,
                rootPath: rootPath,
                backgroundColour: bg?["colour"]?.stringValue,
                backgroundImage: bg?["image"]?.stringValue,
                qlinkBounds: (tab["qlinkBoundsData"]?.arrayValue ?? []).compactMap { $0.stringValue }.compactMap(RectString.parse),
                nodes: builder.nodes,
                canvas: canvas,
                scale: tab["scale"]?.doubleValue ?? 1
            ))
        }
        return result
    }

    /// Reusable component definitions by name, with the path to each definition's value.
    static func localDefinitions(_ pageData: JSON) -> [String: (path: JSONPath, value: JSON)] {
        let base: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")]
        var map: [String: (path: JSONPath, value: JSON)] = [:]
        for (i, entry) in (pageData["componentDefinitions"]?["localComponentDefinitions"]?.arrayValue ?? []).enumerated() {
            guard let key = entry["key"]?.stringValue, let value = entry["value"] else { continue }
            map[key] = (base + [.index(i), .key("value")], value)
        }
        return map
    }

    private struct Builder {
        let definitions: [String: (path: JSONPath, value: JSON)]
        var imported: Set<String> = []
        var nodes: [SceneNode] = []

        mutating func walk(defPath: JSONPath, def: JSON, origin: CGPoint, size: CGSize,
                           depth: Int, shared: String?, idPrefix: String, visited: Set<String>) {
            let entries = def["componentsData"]?.arrayValue ?? []
            for (k, entry) in entries.enumerated() {
                let entryPath = defPath + [.key("componentsData"), .index(k)]
                let component = entry["componentData"]
                let name = component?["name"]?.stringValue ?? "Unnamed"
                let type = component?["type"]?.stringValue ?? "?"
                let data = component?["data"] ?? .null
                let bounds = entry["bounds"]
                let kind = bounds?["boundsType"]?.stringValue ?? "Absolute"

                // Position, relative to the parent.
                var local = RectString.parse(bounds?["bounds"]?.stringValue ?? "") ?? .zero
                if kind == "Proportional" {
                    local = CGRect(x: local.minX * size.width, y: local.minY * size.height,
                                   width: local.width * size.width, height: local.height * size.height)
                }
                let absolute = local.offsetBy(dx: origin.x, dy: origin.y)

                // The handle this entry binds, after remapping.
                var handle: String?
                let remap = entry["handle remapping"]?["map"]?.arrayValue ?? entry["map"]?.arrayValue ?? []
                for pair in remap where pair["key"]?.stringValue == "Data" { handle = pair["value"]?.stringValue }
                if handle == nil, let direct = data["handleName"]?.stringValue, direct.hasPrefix("Parameter") { handle = direct }

                let isContainer = !SkinScene.builtInTypes.contains(type) && definitions[type] != nil
                let nodeID = "\(idPrefix)/\(k)"
                nodes.append(SceneNode(
                    id: nodeID, path: entryPath, name: name, type: type, rect: absolute, depth: depth,
                    sharedDefinition: shared, isContainer: isContainer, handle: handle,
                    boundsKind: kind, data: data,
                    whenVisible: bounds?["whenVisible"]?.stringValue ?? "Always",
                    isImported: !isContainer && definitions[type] == nil && imported.contains(type)))

                if isContainer, !visited.contains(type), let def = definitions[type] {
                    var next = visited
                    next.insert(type)
                    walk(defPath: def.path, def: def.value, origin: absolute.origin, size: absolute.size,
                         depth: depth + 1, shared: type, idPrefix: nodeID, visited: next)
                }
            }
        }
    }
}
