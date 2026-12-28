//
//  LayoutDocument.swift
//  MPC UI Studio
//
//  The SDK's own UI description, ui.json: pages of up to 16 controls on a
//  4 × 4 grid, bound to plugin parameters by name (schemas/ui.schema.json).
//  The SDK generator turns it into TUI.json and Q-Links.json at build time.
//
//  Edits go straight into the JSON tree, so keys this app does not know about
//  (mpe, kit, knobFrames, art, ...) are never lost.
//

import Foundation
import Observation

// MARK: - Control model

nonisolated enum LayoutWidget: String, CaseIterable, Identifiable, Sendable {
    case slider, knob, fader, `switch`, text, empty
    var id: String { rawValue }

    var title: String {
        switch self {
        case .slider: "Slider"
        case .knob: "Knob"
        case .fader: "Fader"
        case .switch: "Switch / radio"
        case .text: "Heading"
        case .empty: "Empty"
        }
    }

    var symbol: String {
        switch self {
        case .slider: "slider.horizontal.3"
        case .knob: "dial.medium"
        case .fader: "slider.horizontal.below.rectangle"
        case .switch: "switch.2"
        case .text: "textformat"
        case .empty: "square.dashed"
        }
    }

    var needsParameter: Bool { self != .text && self != .empty }
}

nonisolated struct LayoutControl: Equatable, Sendable {
    var widget: LayoutWidget = .empty
    var param = ""
    var text = ""
    /// "knob" or "menu"; nil leaves the SDK default.
    var overlay: String?
    /// "auto", "unipolar" or "bipolar" (knob and fader only).
    var polarity: String?
    var visibleWhen: JSON?

    static let empty = LayoutControl()

    init(widget: LayoutWidget = .empty, param: String = "", text: String = "") {
        self.widget = widget
        self.param = param
        self.text = text
    }

    /// A control is either a parameter name (a plain slider) or an object.
    init(json: JSON?) {
        switch json {
        case .string(let s)?:
            if s == "empty" { self.init() } else { self.init(widget: .slider, param: s) }
        case .object(let object)?:
            let widget = object["widget"]?.stringValue.flatMap(LayoutWidget.init(rawValue:)) ?? .slider
            self.init(widget: widget, param: object["param"]?.stringValue ?? "", text: object["text"]?.stringValue ?? "")
            overlay = object["overlay"]?.stringValue
            polarity = object["polarity"]?.stringValue
            visibleWhen = object["visibleWhen"]
        default:
            self.init()
        }
    }

    func json() -> JSON {
        if widget == .empty { return .string("empty") }
        var pairs: [(String, JSON)] = []
        if widget.needsParameter, !param.isEmpty { pairs.append(("param", .string(param))) }
        pairs.append(("widget", .string(widget.rawValue)))
        if widget == .text { pairs.append(("text", .string(text))) }
        if let polarity, widget == .knob || widget == .fader { pairs.append(("polarity", .string(polarity))) }
        if let overlay, widget == .knob || widget == .switch { pairs.append(("overlay", .string(overlay))) }
        if let visibleWhen { pairs.append(("visibleWhen", visibleWhen)) }
        return .object(JSONObject(pairs: pairs))
    }
}

struct LayoutPage: Identifiable {
    var id: Int { index }
    let index: Int
    var name: String
    var background: String
    var artCount: Int
    /// Always 16 slots; trailing ones may be empty.
    var controls: [LayoutControl]
}

// MARK: - Document

@Observable
final class LayoutDocument {
    static let slotCount = 16

    let url: URL
    private(set) var root: JSON
    private(set) var pages: [LayoutPage] = []
    var params: ParameterTable
    var currentPage = 0
    var selectedSlot: Int?
    private(set) var isDirty = false

    private var undoStack: [JSON] = []
    private var redoStack: [JSON] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var page: LayoutPage? { pages.indices.contains(currentPage) ? pages[currentPage] : nil }

    init(url: URL, root: JSON, params: ParameterTable) {
        self.url = url
        self.root = root
        self.params = params
        rebuild()
    }

    static func open(_ url: URL, params: ParameterTable) throws -> LayoutDocument {
        let root = try JSONParser.parse(try Data(contentsOf: url))
        guard root["pages"]?.arrayValue != nil else { throw SkinError.invalid("ui.json has no pages array") }
        return LayoutDocument(url: url, root: root, params: params)
    }

    func save() throws {
        let backup = url.appendingPathExtension("original")
        if !FileManager.default.fileExists(atPath: backup.path) { try? FileManager.default.copyItem(at: url, to: backup) }
        try JSONWriter.data(root, trailingNewline: true).write(to: url, options: .atomic)
        isDirty = false
    }

    // MARK: Style

    struct Style: Equatable {
        var background = "ff1e1d1e", accent = "ffd31145", text = "ffffffff", muted = "ff9a9a9e"
    }

    var style: Style {
        var s = Style()
        let object = root["style"]
        s.background = object?["background"]?.stringValue ?? s.background
        s.accent = object?["accent"]?.stringValue ?? s.accent
        s.text = object?["text"]?.stringValue ?? s.text
        s.muted = object?["muted"]?.stringValue ?? s.muted
        return s
    }

    var kitDescription: String {
        switch root["kit"] {
        case .string(let s)?: s
        case .object(let o)?: o["theme"]?.stringValue ?? "custom"
        default: "mpc-red (default)"
        }
    }

    var qlinkGroupsByRow: Bool { root["qlinkGroups"]?.stringValue == "rows" }

    func setStyle(_ key: String, hex: String) {
        edit { tree in
            if tree["style"] == nil { tree["style"] = .object(JSONObject()) }
            tree.setValue(.string(hex), at: [.key("style"), .key(key)])
        }
    }

    func setQLinkGroups(rows: Bool) {
        edit { $0["qlinkGroups"] = .string(rows ? "rows" : "columns") }
    }

    // MARK: Editing core

    private func rebuild() {
        pages = (root["pages"]?.arrayValue ?? []).enumerated().map { index, json in
            var controls = (json["controls"]?.arrayValue ?? []).prefix(Self.slotCount).map { LayoutControl(json: $0) }
            while controls.count < Self.slotCount { controls.append(.empty) }
            return LayoutPage(index: index, name: json["name"]?.stringValue ?? "\(index + 1)",
                              background: json["background"]?.stringValue ?? "",
                              artCount: json["art"]?.arrayValue?.count ?? 0, controls: controls)
        }
        if currentPage >= pages.count { currentPage = max(0, pages.count - 1) }
    }

    private func edit(_ change: (inout JSON) -> Void) {
        let before = root
        var copy = root
        change(&copy)
        guard copy != before else { return }
        undoStack.append(before)
        redoStack.removeAll()
        root = copy
        isDirty = true
        rebuild()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(root); root = previous; isDirty = true; rebuild()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(root); root = next; isDirty = true; rebuild()
    }

    // MARK: Controls

    private func controlsPath(_ page: Int) -> JSONPath { [.key("pages"), .index(page), .key("controls")] }

    func setControl(_ control: LayoutControl, page: Int, slot: Int) {
        guard pages.indices.contains(page), (0..<Self.slotCount).contains(slot) else { return }
        edit { tree in
            var list = tree.value(at: controlsPath(page))?.arrayValue ?? []
            while list.count <= slot { list.append(.string("empty")) }
            list[slot] = control.json()
            // Drop trailing empties so the file stays tidy.
            while list.last == .string("empty") { list.removeLast() }
            tree.setValue(.array(list), at: controlsPath(page))
        }
    }

    func swapSlots(page: Int, _ a: Int, _ b: Int) {
        guard pages.indices.contains(page), a != b else { return }
        let first = pages[page].controls[a], second = pages[page].controls[b]
        edit { tree in
            var list = (tree.value(at: controlsPath(page))?.arrayValue ?? [])
            while list.count < Self.slotCount { list.append(.string("empty")) }
            list[a] = second.json()
            list[b] = first.json()
            while list.last == .string("empty") { list.removeLast() }
            tree.setValue(.array(list), at: controlsPath(page))
        }
        selectedSlot = b
    }

    // MARK: Pages

    func addPage(named name: String) {
        guard pages.count < 32 else { return }
        edit { tree in
            var list = tree["pages"]?.arrayValue ?? []
            list.append(.object(JSONObject(pairs: [("name", .string(String(name.prefix(8)))), ("controls", .array([]))])))
            tree["pages"] = .array(list)
        }
        currentPage = pages.count - 1
        selectedSlot = nil
    }

    func removePage(_ index: Int) {
        guard pages.count > 1, pages.indices.contains(index) else { return }
        edit { $0.removeValue(at: [.key("pages"), .index(index)]) }
        selectedSlot = nil
    }

    func renamePage(_ index: Int, to name: String) {
        edit { $0.setValue(.string(String(name.prefix(8))), at: [.key("pages"), .index(index), .key("name")]) }
    }

    func movePage(_ index: Int, by step: Int) {
        let target = index + step
        guard pages.indices.contains(index), pages.indices.contains(target) else { return }
        edit { tree in
            var list = tree["pages"]?.arrayValue ?? []
            list.insert(list.remove(at: index), at: target)
            tree["pages"] = .array(list)
        }
        currentPage = target
    }

    // MARK: Radio rule

    /// Verdict for a switch bound to a choice parameter.
    func radioVerdict(for control: LayoutControl) -> RadioLabelRule.Verdict? {
        guard control.widget == .switch, let p = params.parameter(named: control.param), p.isChoice else { return nil }
        return RadioLabelRule.evaluate(choices: p.choices)
    }

    struct RadioProblem: Identifiable {
        let id = UUID()
        let page: Int
        let slot: Int
        let param: String
        let reason: String
        /// Short forms to rename the choices to in the plugin code, when a clean set exists.
        let suggestedLabels: [String]?
    }

    /// The generated segment captions are the plugin's own choice labels, so a switch is a
    /// problem when any label is over three characters. Either rename the choices (when a clean
    /// short set exists) or use a knob with the menu overlay.
    func radioProblem(for control: LayoutControl, page: Int, slot: Int) -> RadioProblem? {
        guard control.widget == .switch, let p = params.parameter(named: control.param), p.isChoice else { return nil }
        switch RadioLabelRule.evaluate(choices: p.choices).outcome {
        case .useKnobWithMenu(let reason):
            return RadioProblem(page: page, slot: slot, param: control.param, reason: reason, suggestedLabels: nil)
        case .fits(let labels):
            let long = RadioLabelRule.violations(in: p.choices)
            guard !long.isEmpty else { return nil }
            return RadioProblem(page: page, slot: slot, param: control.param,
                                reason: "labels longer than 3 characters: \(long.joined(separator: ", "))", suggestedLabels: labels)
        }
    }

    /// Every switch whose choice labels cannot be shown as 3-character radio buttons.
    func radioProblems() -> [RadioProblem] {
        pages.flatMap { page in
            page.controls.enumerated().compactMap { slot, control in radioProblem(for: control, page: page.index, slot: slot) }
        }
    }

    /// Replace a switch by a knob with the menu overlay, which lists every option in full.
    func convertToKnobWithMenu(page: Int, slot: Int) {
        var control = pages[page].controls[slot]
        control.widget = .knob
        control.overlay = "menu"
        control.polarity = nil
        setControl(control, page: page, slot: slot)
    }
}
