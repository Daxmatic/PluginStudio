//
//  PresetBank.swift
//  MPC UI Studio
//
//  A plugin's factory presets: presets/presets.json in the project, in the SDK's own format
//  (docs/presets.md). The SDK makes the MPC's .xpl files from it when the project is built.
//  This file reads and writes the JSON and knows the MPC's naming rules; checks are in PresetRules.
//

import Foundation
import Observation

/// One parameter a preset sets, by the parameter's id.
nonisolated struct PresetValue: Identifiable, Equatable, Sendable {
    var id: String
    var value: JSON
}

nonisolated struct PresetEntry: Identifiable, Equatable, Sendable {
    let id = UUID()
    var name = "New preset"
    var group = ""
    var folder = ""
    /// Nil: one more than the one before (the first is 1).
    var number: Int?
    /// "" for the parameter defaults, an earlier preset's name, or "program:<name>".
    var base = ""
    var values: [PresetValue] = []
    /// Keys this app does not edit, kept as they were.
    var extra: [JSONObject.Member] = []

    static func == (a: PresetEntry, b: PresetEntry) -> Bool {
        a.id == b.id && a.name == b.name && a.group == b.group && a.folder == b.folder && a.number == b.number
            && a.base == b.base && a.values == b.values && a.extra == b.extra
    }
}

@Observable
final class PresetBank {
    let url: URL
    var entries: [PresetEntry] = [] { didSet { isDirty = true } }
    private(set) var isDirty = false
    /// The top-level keys other than "presets", kept as they were.
    private var rootExtras: [JSONObject.Member] = []
    private(set) var loadError: String?

    static func fileURL(in project: URL) -> URL { project.appending(path: "presets/presets.json") }

    init(project: URL) {
        url = Self.fileURL(in: project)
        load()
    }

    var fileExists: Bool { FileManager.default.fileExists(atPath: url.path) }

    func load() {
        loadError = nil
        defer { isDirty = false }
        guard let data = try? Data(contentsOf: url) else { entries = []; return }
        do {
            let root = try JSONParser.parse(data)
            rootExtras = (root.objectValue?.members ?? []).filter { $0.key != "presets" }
            entries = (root["presets"]?.arrayValue ?? []).compactMap(Self.entry(from:))
        } catch {
            entries = []
            loadError = "presets.json could not be read: \(error)"
        }
    }

    func save() throws {
        var root = JSONObject(rootExtras)
        root["presets"] = .array(entries.map(Self.json(of:)))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(JSONWriter.string(.object(root), trailingNewline: true).utf8).write(to: url, options: .atomic)
        isDirty = false
    }

    // MARK: Editing

    /// A new preset after `index` (or at the end), starting from the defaults.
    @discardableResult
    func add(after index: Int? = nil, copying source: PresetEntry? = nil) -> PresetEntry {
        var entry = source ?? PresetEntry()
        entry = PresetEntry(name: source.map { $0.name + " copy" } ?? "New preset", group: entry.group, folder: entry.folder,
                            number: nil, base: entry.base, values: entry.values, extra: entry.extra)
        entries.insert(entry, at: index.map { min($0 + 1, entries.count) } ?? entries.count)
        return entry
    }

    func remove(_ id: PresetEntry.ID) { entries.removeAll { $0.id == id } }

    func move(_ id: PresetEntry.ID, by offset: Int) {
        guard let from = entries.firstIndex(where: { $0.id == id }) else { return }
        let to = from + offset
        guard entries.indices.contains(to) else { return }
        entries.swapAt(from, to)
    }

    /// Change one preset in place.
    func update(_ id: PresetEntry.ID, _ change: (inout PresetEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        var copy = entries[index]
        change(&copy)
        if copy != entries[index] { entries[index] = copy }
    }

    // MARK: JSON

    private nonisolated static func entry(from json: JSON) -> PresetEntry? {
        guard let object = json.objectValue else { return nil }
        let known: Set<String> = ["name", "group", "folder", "number", "base", "values"]
        return PresetEntry(
            name: object["name"]?.stringValue ?? "",
            group: object["group"]?.stringValue ?? "",
            folder: object["folder"]?.stringValue ?? "",
            number: object["number"]?.intValue,
            base: object["base"]?.stringValue ?? "",
            values: (object["values"]?.objectValue?.members ?? []).map { PresetValue(id: $0.key, value: $0.value) },
            extra: object.members.filter { !known.contains($0.key) })
    }

    private nonisolated static func json(of entry: PresetEntry) -> JSON {
        var object = JSONObject()
        if !entry.group.isEmpty { object["group"] = .string(entry.group) }
        if !entry.folder.isEmpty { object["folder"] = .string(entry.folder) }
        object["name"] = .string(entry.name)
        if let number = entry.number { object["number"] = .int(number) }
        if !entry.base.isEmpty { object["base"] = .string(entry.base) }
        if !entry.values.isEmpty {
            object["values"] = .object(JSONObject(entry.values.map { JSONObject.Member(key: $0.id, value: $0.value) }))
        }
        for member in entry.extra { object.append(member.key, member.value) }
        return .object(object)
    }
}
