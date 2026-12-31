//
//  Parameters.swift
//  MPC UI Studio
//
//  Plugin parameter data (build/params.full.json or build/params.json) and
//  the radio-button label rules.  Loading is deliberately lenient: the SDK's
//  params.json is guessed from display text while params.full.json is exact,
//  and shipped plugins (e.g. AIR Fabric Select) have neither.
//

import Foundation

struct PluginParameter: Identifiable, Hashable {
    enum Kind: String { case float, int, bool, choice, unknown }

    var id: Int { index }
    let index: Int
    var name: String
    var stringID: String?
    var kind: Kind = .unknown
    var unit: String = ""
    var minValue: Double?
    var maxValue: Double?
    var defaultValue: Double?
    var defaultNormalised: Double?
    var choices: [String] = []

    nonisolated var isChoice: Bool { kind == .choice || choices.count >= 2 }
    /// A switch: a bool, or a choice of exactly two.
    nonisolated var isOnOff: Bool { kind == .bool || choices.count == 2 }
}

struct ParameterTable {
    var parameters: [PluginParameter] = []
    /// File the data came from, if any.
    var source: URL?

    nonisolated var isEmpty: Bool { parameters.isEmpty }

    func parameter(at index: Int) -> PluginParameter? {
        parameters.first(where: { $0.index == index })
    }

    func parameter(named name: String) -> PluginParameter? {
        parameters.first(where: { $0.name == name })
            ?? parameters.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
    }

    /// Display name for a handle such as "Parameter 7".
    func displayName(forHandle handle: String) -> String {
        guard let index = Self.parameterIndex(of: handle) else { return handle }
        return parameter(at: index)?.name ?? "Parameter \(index)"
    }

    nonisolated static func parameterIndex(of handle: String) -> Int? {
        let prefix = "Parameter "
        guard handle.hasPrefix(prefix) else { return nil }
        return Int(handle.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces))
    }

    // MARK: Loading

    /// Look for parameter data near a skin or project folder. Prefers the exact
    /// params.full.json over the guessed params.json.
    static func discover(near folder: URL) -> ParameterTable {
        let names = ["params.full.json", "params.json"]
        let bases = [folder, folder.appending(path: "build"),
                     folder.deletingLastPathComponent(),
                     folder.deletingLastPathComponent().appending(path: "build")]
        for name in names {
            for base in bases {
                let url = base.appending(path: name)
                if let table = load(url) { return table }
            }
        }
        return ParameterTable()
    }

    static func load(_ url: URL) -> ParameterTable? {
        guard let data = try? Data(contentsOf: url), let json = try? JSONParser.parse(data) else { return nil }
        let list: [JSON]
        if let array = json.arrayValue { list = array }
        else if let array = (json["params"] ?? json["parameters"])?.arrayValue { list = array }
        else { return nil }

        var table = ParameterTable(source: url)
        for (position, entry) in list.enumerated() {
            guard entry.objectValue != nil else { continue }
            var p = PluginParameter(index: entry["index"]?.intValue ?? position,
                                    name: entry["name"]?.stringValue ?? "Parameter \(position)")
            p.stringID = entry["id"]?.stringValue
            let kindText = (entry["kind"] ?? entry["type"])?.stringValue?.lowercased() ?? ""
            p.kind = PluginParameter.Kind(rawValue: kindText) ?? .unknown
            p.unit = (entry["unit"] ?? entry["label"])?.stringValue ?? ""
            p.minValue = entry["min"]?.doubleValue
            p.maxValue = entry["max"]?.doubleValue
            p.defaultValue = entry["default"]?.doubleValue
            p.defaultNormalised = entry["defaultNormalised"]?.doubleValue
            let rawChoices = (entry["choices"] ?? entry["options"] ?? entry["values"])?.arrayValue ?? []
            p.choices = rawChoices.compactMap(\.stringValue)
            if p.kind == .unknown, p.choices.count >= 2 { p.kind = .choice }
            table.parameters.append(p)
        }
        return table.parameters.isEmpty ? nil : table
    }
}

// MARK: - Radio label rules

/// Radio groups (segment buttons) may show at most three characters per label,
/// so every button stays large and readable.  Anything that cannot be
/// abbreviated cleanly becomes a knob with a menu overlay instead.
nonisolated enum RadioLabelRule {
    static let maxLength = 3

    struct Verdict: Equatable {
        enum Outcome: Equatable {
            /// Every label already fits, or fits after the suggested short forms.
            case fits(labels: [String])
            /// No clean, unique 3-character form exists, or there are too many options.
            case useKnobWithMenu(reason: String)
        }
        let outcome: Outcome
        var isCompliant: Bool { if case .fits = outcome { true } else { false } }
    }

    /// Hand-picked abbreviations that read better than a mechanical cut.
    private static let known: [String: String] = [
        "sine": "Sin", "triangle": "Tri", "saw": "Saw", "sawtooth": "Saw", "square": "Sqr",
        "pulse": "Pul", "noise": "Noi", "envelope": "Env", "off": "Off", "on": "On",
        "low": "Low", "high": "Hi", "mid": "Mid", "band": "Bnd", "lowpass": "LP", "highpass": "HP",
        "bandpass": "BP", "notch": "Ntc", "mono": "Mon", "stereo": "Ste", "left": "L", "right": "R",
        "lfo": "LFO", "poly": "Ply", "legato": "Leg", "up": "Up", "down": "Dwn", "random": "Rnd",
        "forward": "Fwd", "reverse": "Rev", "linear": "Lin", "exponential": "Exp", "soft": "Sft",
        "hard": "Hrd", "dry": "Dry", "wet": "Wet", "slow": "Slo", "fast": "Fst", "free": "Fre",
        "sync": "Syn", "manual": "Man", "auto": "Aut", "normal": "Nor", "bright": "Brt", "dark": "Drk"
    ]

    /// Displayed length: characters, not bytes.
    static func displayLength(_ label: String) -> Int { label.count }

    /// Evaluate a choice group for use as radio buttons.
    static func evaluate(choices: [String]) -> Verdict {
        guard (2...4).contains(choices.count) else {
            return Verdict(outcome: .useKnobWithMenu(reason: "\(choices.count) options — radio groups hold 2 to 4"))
        }
        var shortLabels: [String] = []
        for choice in choices {
            guard let short = abbreviate(choice) else {
                return Verdict(outcome: .useKnobWithMenu(reason: "“\(choice)” has no clear 3-character form"))
            }
            shortLabels.append(short)
        }
        let unique = Set(shortLabels.map { $0.lowercased() })
        guard unique.count == shortLabels.count else {
            return Verdict(outcome: .useKnobWithMenu(reason: "short forms would not be unique"))
        }
        return Verdict(outcome: .fits(labels: shortLabels))
    }

    /// A recognisable form of at most three characters, or nil when none is clear.
    static func abbreviate(_ label: String) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if displayLength(trimmed) <= maxLength { return trimmed }
        if let hit = known[trimmed.lowercased()] { return hit }
        // Numbers and symbols (e.g. "16th", "1/8") do not abbreviate cleanly.
        if trimmed.contains(where: \.isNumber) { return nil }
        // Single clean word: first three letters, only if it stays recognisable.
        let words = trimmed.split(separator: " ")
        if words.count == 1 {
            let candidate = String(trimmed.prefix(maxLength))
            return candidate.capitalized
        }
        // Multi-word: initials, which only works for two or three words.
        if (2...3).contains(words.count) {
            return String(words.compactMap(\.first)).uppercased()
        }
        return nil
    }

    /// Labels in a group that break the rule today.
    static func violations(in labels: [String]) -> [String] {
        labels.filter { displayLength($0) > maxLength }
    }
}
