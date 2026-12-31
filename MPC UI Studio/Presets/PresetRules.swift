//
//  PresetRules.swift
//  MPC UI Studio
//
//  What the MPC and the SDK's presets.py insist on, checked before a build says so:
//  numbering and file names (docs/presets.md), name characters, and every value against the plugin's parameters.
//

import Foundation

nonisolated struct PresetIssue: Identifiable, Equatable, Sendable {
    enum Severity: String, Sendable { case error, warning }
    let id = UUID()
    var severity: Severity
    var message: String
    /// The preset it is about, when it is about one.
    var preset: PresetEntry.ID?

    static func == (a: PresetIssue, b: PresetIssue) -> Bool {
        a.severity == b.severity && a.message == b.message && a.preset == b.preset
    }
}

nonisolated enum PresetRules {
    static let maxNameLength = 60
    static let forbiddenCharacters = CharacterSet(charactersIn: "/\\:*?\"<>|")

    /// The number each preset gets: its own, or one more than the one before (the first is 1).
    static func effectiveNumbers(_ entries: [PresetEntry]) -> [Int] {
        var result: [Int] = []
        for entry in entries { result.append(entry.number ?? ((result.last ?? 0) + 1)) }
        // The first preset without a number is 1, not "one more than nothing".
        return result
    }

    /// A name as the MPC will read it: a hyphen would split the file name, so the SDK turns it into a space.
    static func fileSafe(_ text: String) -> String { text.replacingOccurrences(of: "-", with: " ") }

    /// "007-Group-Folder-Name.xpl", as presets.py names the file. A group needs a folder to count.
    static func fileNames(for entries: [PresetEntry]) -> [String] {
        let numbers = effectiveNumbers(entries)
        let width = max(3, String(numbers.max() ?? 0).count)
        return entries.indices.map { i in
            let entry = entries[i]
            var parts = [String(format: "%0\(width)d", numbers[i])]
            if !entry.folder.isEmpty {
                if !entry.group.isEmpty { parts.append(fileSafe(entry.group)) }
                parts.append(fileSafe(entry.folder))
            }
            parts.append(fileSafe(entry.name))
            return parts.joined(separator: "-") + ".xpl"
        }
    }

    static func check(_ entries: [PresetEntry], params: ParameterTable, pluginHasPrograms: Bool) -> [PresetIssue] {
        var issues: [PresetIssue] = []
        func add(_ severity: PresetIssue.Severity, _ message: String, _ entry: PresetEntry? = nil) {
            issues.append(PresetIssue(severity: severity, message: message, preset: entry?.id))
        }
        guard !entries.isEmpty else { return issues }

        if pluginHasPrograms {
            add(.error, "The plugin's code has built-in programs (addProgram). A plugin ships either built-in programs or preset files, never both; move them into presets.json and remove the addProgram calls.")
        }

        let numbers = effectiveNumbers(entries)
        if numbers.first != 0 {
            add(.warning, "The first preset is the plugin's default sound. Give it number 0 (an Init or a clean basic patch).", entries.first)
        }
        let files = fileNames(for: entries)

        for (i, entry) in entries.enumerated() {
            let label = entry.name.isEmpty ? "Preset \(i + 1)" : "“\(entry.name)”"
            if entry.name.trimmingCharacters(in: .whitespaces).isEmpty { add(.error, "\(label) has no name.", entry) }
            for (kind, text) in [("name", entry.name), ("folder", entry.folder), ("group", entry.group)] {
                if text.unicodeScalars.contains(where: forbiddenCharacters.contains) {
                    add(.error, "The \(kind) of \(label) contains one of / \\ : * ? \" < > |, which a file name cannot have.", entry)
                }
                if text.hasSuffix(".") { add(.error, "The \(kind) of \(label) ends with a dot.", entry) }
                if text.contains("-") {
                    add(.warning, "The \(kind) of \(label) has a hyphen. The MPC splits file names at hyphens, so it becomes a space.", entry)
                }
            }
            if entry.name.count > maxNameLength { add(.error, "The name of \(label) is longer than \(maxNameLength) characters.", entry) }
            if !entry.group.isEmpty, entry.folder.isEmpty {
                add(.error, "\(label) has a group but no folder. The MPC reads that as a folder, so give it a folder.", entry)
            }
            if i > 0, numbers[i] <= numbers[i - 1] {
                add(.error, "\(label) is number \(numbers[i]), not higher than the one before (\(numbers[i - 1])). Numbers must increase down the list.", entry)
            }
            if files[..<i].contains(files[i]) { add(.error, "\(label) would get the same file name as an earlier preset.", entry) }

            if !entry.base.isEmpty, !entry.base.hasPrefix("program:"),
               !entries[..<i].contains(where: { $0.name == entry.base }) {
                add(.error, "\(label) starts from “\(entry.base)”, which is not an earlier preset.", entry)
            }
            checkValues(of: entry, label: label, params: params, add: add)
        }
        return issues
    }

    private static func checkValues(of entry: PresetEntry, label: String, params: ParameterTable,
                                    add: (PresetIssue.Severity, String, PresetEntry?) -> Void) {
        var seen = Set<String>()
        for value in entry.values {
            if !seen.insert(value.id).inserted { add(.warning, "\(label) sets “\(value.id)” more than once.", entry) }
            guard !params.isEmpty else { continue }
            guard let parameter = params.parameters.first(where: { $0.stringID == value.id }) else {
                let near = params.parameters.compactMap(\.stringID).first { $0.lowercased().hasPrefix(value.id.lowercased().prefix(3)) }
                add(.error, "\(label) sets “\(value.id)”, which is not a parameter id of this plugin."
                    + (near.map { " Did you mean “\($0)”?" } ?? ""), entry)
                continue
            }
            if parameter.isChoice, !parameter.choices.isEmpty {
                if let label2 = value.value.stringValue, !parameter.choices.contains(label2) {
                    add(.error, "\(label): “\(label2)” is not a choice of “\(value.id)” (\(parameter.choices.joined(separator: ", "))).", entry)
                } else if let n = value.value.intValue, !parameter.choices.indices.contains(n) {
                    add(.error, "\(label): choice number \(n) does not exist for “\(value.id)”.", entry)
                }
            } else if let number = value.value.doubleValue, let lo = parameter.minValue, let hi = parameter.maxValue,
                      number < lo || number > hi {
                add(.error, "\(label): \(value.id) = \(number) is outside its range \(lo) to \(hi).", entry)
            }
        }
    }
}
