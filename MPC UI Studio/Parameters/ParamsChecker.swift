//
//  ParamsChecker.swift
//  MPC UI Studio
//
//  Native replacement for the skill's missing check_params.py: every parameter
//  must be completely declared.
//
//  Two checks:
//   • Source: floatParam / logParam / intParam calls without a unit argument,
//     and choiceParam lists with fewer than two distinct options.
//   • Data:   build/params.full.json (from `host_sim <lib> describe`) for ids,
//     names, limits, defaults, units and choices.
//

import Foundation

nonisolated struct ParamIssue: Identifiable, Hashable, Sendable {
    enum Severity: String, Sendable { case error, warning, note }

    let id = UUID()
    var severity: Severity
    var message: String
    /// How to fix it.
    var fix: String
    var location: String?

    var line: String {
        let place = location.map { "\($0): " } ?? ""
        return "\(severity.rawValue.uppercased()) \(place)\(message)" + (fix.isEmpty ? "" : " — \(fix)")
    }
}

nonisolated enum ParamsChecker {

    // MARK: Data (params.full.json)

    static func checkData(_ root: JSON) -> [ParamIssue] {
        guard let list = root["params"]?.arrayValue else {
            return [ParamIssue(severity: .error, message: "No \"params\" list in the parameter data.", fix: "Run the build again to regenerate it.")]
        }
        var issues: [ParamIssue] = []
        var seenIDs: [String: Int] = [:]

        for (position, p) in list.enumerated() {
            let index = p["index"]?.intValue ?? position
            let name = p["name"]?.stringValue ?? ""
            let tag = "parameter \(index)" + (name.isEmpty ? "" : " “\(name)”")
            func add(_ severity: ParamIssue.Severity, _ message: String, _ fix: String = "") {
                issues.append(ParamIssue(severity: severity, message: message, fix: fix, location: tag))
            }

            // Identity
            let id = p["id"]?.stringValue ?? ""
            if id.isEmpty { add(.error, "has no id", "give addParam a non-empty, unique id") }
            else if let first = seenIDs[id] { add(.error, "id “\(id)” is already used by parameter \(first)", "ids must be unique") }
            else { seenIDs[id] = index }
            if name.trimmingCharacters(in: .whitespaces).isEmpty { add(.error, "has no name", "the name is the label shown on the MPC") }

            let kind = p["kind"]?.stringValue ?? ""
            let min = p["min"]?.doubleValue, max = p["max"]?.doubleValue
            let value = p["default"]?.doubleValue
            let isLog = p["log"] == .bool(true)

            switch kind {
            case "float", "int":
                if (p["unit"]?.stringValue ?? "").isEmpty {
                    add(.note, "has no unit", "pass \"Hz\", \"dB\", \"%\", \"ms\"… or an explicit \"\" if it is truly unitless")
                }
                guard let min, let max else {
                    add(.warning, "has no limits in the data", "build and run host_sim describe so the exact range is known")
                    break
                }
                if !(min < max) { add(.error, "min (\(fmt(min))) must be below max (\(fmt(max)))") }
                if let value, value < min || value > max { add(.error, "default \(fmt(value)) is outside \(fmt(min))…\(fmt(max))") }
                if isLog, min <= 0 { add(.error, "log parameter needs min above 0 (it is \(fmt(min)))", "use floatParam, or raise min") }
                if kind == "int" {
                    if min != min.rounded() || max != max.rounded() { add(.error, "int parameter needs whole-number limits") }
                    if let value, value != value.rounded() { add(.error, "int parameter default \(fmt(value)) is not a whole number") }
                }
            case "choice":
                let choices = (p["choices"]?.arrayValue ?? []).compactMap(\.stringValue)
                if choices.count < 2 { add(.error, "choice parameter has \(choices.count) option\(choices.count == 1 ? "" : "s")", "give at least two distinct options") }
                else if Set(choices).count < 2 { add(.error, "all choices are the same", "give at least two distinct options") }
                else if Set(choices).count != choices.count { add(.warning, "has duplicate choices", "every option should be unique") }
                if let value, value < 0 || value >= Double(choices.count) { add(.error, "default index \(fmt(value)) is outside the \(choices.count) choices") }
            case "bool":
                break
            default:
                add(.warning, "has an unknown kind “\(kind)”")
            }
        }
        if list.isEmpty { issues.append(ParamIssue(severity: .warning, message: "The plugin declares no parameters.", fix: "")) }
        return issues
    }

    /// Adds `defaultPlain` and `defaultNormalised` (0…1) to each parameter, the way the skill's script did.
    /// Skewed floats are left without a normalised value because the framework's skew formula is not public.
    static func enrich(_ root: JSON) -> JSON {
        guard var list = root["params"]?.arrayValue else { return root }
        for i in list.indices {
            guard var object = list[i].objectValue else { continue }
            let value = object["default"]?.doubleValue
            let min = object["min"]?.doubleValue ?? 0, max = object["max"]?.doubleValue ?? 1
            let kind = object["kind"]?.stringValue ?? ""
            let count = (object["choices"]?.arrayValue ?? []).count
            var normalised: Double?
            if let value {
                switch kind {
                case "bool": normalised = value != 0 ? 1 : 0
                case "choice": normalised = count > 1 ? value / Double(count - 1) : 0
                case "float", "int":
                    if object["log"] == .bool(true), min > 0, max > min, value > 0 {
                        normalised = (log(value) - log(min)) / (log(max) - log(min))
                    } else if (object["skew"]?.doubleValue ?? 1) == 1, max > min {
                        normalised = (value - min) / (max - min)
                    }
                default: break
                }
            }
            object["defaultPlain"] = value.map(JSON.double)
            if let normalised { object["defaultNormalised"] = .double(((Swift.max(0, Swift.min(1, normalised))) * 1e6).rounded() / 1e6) }
            list[i] = .object(object)
        }
        var out = root
        out.setValue(.array(list), at: [.key("params")])
        return out
    }

    private static func fmt(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

    // MARK: Source lint

    /// Check `addParam(...)` declarations in a C++ source file.
    static func lintSource(_ text: String, file: String) -> [ParamIssue] {
        let source = Array(maskComments(text))
        var issues: [ParamIssue] = []
        let names = ["floatParam", "logParam", "intParam", "choiceParam"]

        var i = 0
        while i < source.count {
            // Find an identifier that is one of the declaration helpers, followed by "(".
            guard source[i].isLetter || source[i] == "_" else { i += 1; continue }
            var j = i
            while j < source.count, source[j].isLetter || source[j].isNumber || source[j] == "_" { j += 1 }
            let word = String(source[i..<j])
            i = j
            guard names.contains(word) else { continue }
            var k = j
            while k < source.count, source[k].isWhitespace { k += 1 }
            guard k < source.count, source[k] == "(", let close = matchingParen(source, open: k) else { continue }

            let args = splitArguments(Array(source[(k + 1)..<close]))
            let line = source[0..<k].filter { $0 == "\n" }.count + 1
            let place = "\(file):\(line)"
            let first = args.first ?? ""

            // Skip function definitions and declarations ("ParamSpec floatParam(const char* id, …").
            if args.contains(where: { $0.contains("const ") || $0.contains("std::string ") }) || (!first.contains("\"") && first.contains(" ") && !first.contains("(")) {
                continue
            }
            let id = first.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let label = id.isEmpty ? word : "\(word)(\"\(id)\")"

            switch word {
            case "floatParam", "logParam", "intParam":
                // id, name, min, max, default, unit [, decimals]
                if args.count < 6 {
                    issues.append(ParamIssue(
                        severity: .error, message: "\(label) has no unit argument", fix: "add a unit such as \"Hz\", \"dB\", \"%\" or an explicit \"\"", location: place))
                }
            default:
                // choiceParam(id, name, {"A","B",…}, default)
                if args.count >= 3 {
                    let list = args[2]
                    if list.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
                        let options = literalStrings(in: list)
                        if options.count < 2 || Set(options).count < 2 {
                            issues.append(ParamIssue(
                                severity: .error, message: "\(label) needs at least two distinct options (found \(Set(options).count))",
                                fix: "list every option", location: place))
                        }
                    }
                }
            }
        }
        return issues
    }

    // MARK: Fix: missing units

    /// Add an explicit empty unit `""` to every float/log/int parameter declared without one, which the SDK
    /// requires. An empty unit is always valid; change it to "Hz", "dB" … where the value has one.
    /// Returns the new text and how many declarations were changed.
    static func addingMissingUnits(to text: String) -> (text: String, count: Int) {
        let original = Array(text)
        let source = Array(maskComments(text))      // same length as `original`
        guard source.count == original.count else { return (text, 0) }
        var insertions: [Int] = []
        let names = ["floatParam", "logParam", "intParam"]
        var i = 0
        while i < source.count {
            guard source[i].isLetter || source[i] == "_" else { i += 1; continue }
            var j = i
            while j < source.count, source[j].isLetter || source[j].isNumber || source[j] == "_" { j += 1 }
            let word = String(source[i..<j])
            i = j
            guard names.contains(word) else { continue }
            var k = j
            while k < source.count, source[k].isWhitespace { k += 1 }
            guard k < source.count, source[k] == "(", let close = matchingParen(source, open: k) else { continue }
            let args = splitArguments(Array(source[(k + 1)..<close]))
            let first = args.first ?? ""
            if args.contains(where: { $0.contains("const ") || $0.contains("std::string ") })
                || (!first.contains("\"") && first.contains(" ") && !first.contains("(")) { continue }
            guard args.count == 5 else { continue }
            // Insert right after the last real character of the fifth argument.
            var end = close
            while end > k + 1, source[end - 1].isWhitespace { end -= 1 }
            insertions.append(end)
        }
        var result = original
        for offset in insertions.sorted(by: >) { result.insert(contentsOf: Array(", \"\""), at: offset) }
        return (String(result), insertions.count)
    }

    /// Apply `addingMissingUnits` to every source file of a project. Returns how many declarations changed.
    @discardableResult
    static func addMissingUnits(in project: URL) -> Int {
        var total = 0
        for url in sourceFiles(in: project) {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let fixed = addingMissingUnits(to: text)
            guard fixed.count > 0, (try? fixed.text.write(to: url, atomically: true, encoding: .utf8)) != nil else { continue }
            total += fixed.count
        }
        return total
    }

    /// Replace comments with spaces (keeping newlines) so offsets and line numbers stay right.
    static func maskComments(_ text: String) -> String {
        var out = ""
        let chars = Array(text)
        var i = 0
        var inString = false
        while i < chars.count {
            let c = chars[i]
            if inString {
                out.append(c)
                if c == "\\", i + 1 < chars.count { out.append(chars[i + 1]); i += 2; continue }
                if c == "\"" { inString = false }
                i += 1
            } else if c == "\"" {
                inString = true; out.append(c); i += 1
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                while i < chars.count, chars[i] != "\n" { out.append(" "); i += 1 }
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                out.append("  "); i += 2
                while i < chars.count, !(chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "/") {
                    out.append(chars[i] == "\n" ? "\n" : " "); i += 1
                }
                if i < chars.count { out.append("  "); i += 2 }
            } else {
                out.append(c); i += 1
            }
        }
        return out
    }

    private static func matchingParen(_ s: [Character], open: Int) -> Int? {
        var depth = 0
        var inString = false
        var i = open
        while i < s.count {
            let c = s[i]
            if inString {
                if c == "\\" { i += 2; continue }
                if c == "\"" { inString = false }
            } else if c == "\"" { inString = true }
            else if c == "(" { depth += 1 }
            else if c == ")" { depth -= 1; if depth == 0 { return i } }
            i += 1
        }
        return nil
    }

    /// Split at top-level commas, ignoring commas inside strings, parentheses, braces and brackets.
    private static func splitArguments(_ s: [Character]) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        var inString = false
        var i = 0
        while i < s.count {
            let c = s[i]
            if inString {
                current.append(c)
                if c == "\\", i + 1 < s.count { current.append(s[i + 1]); i += 2; continue }
                if c == "\"" { inString = false }
            } else if c == "\"" { inString = true; current.append(c) }
            else if "({[".contains(c) { depth += 1; current.append(c) }
            else if ")}]".contains(c) { depth -= 1; current.append(c) }
            else if c == ",", depth == 0 { parts.append(current); current = "" }
            else { current.append(c) }
            i += 1
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(current) }
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func literalStrings(in text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inString = false
        var escaped = false
        for c in text {
            if inString {
                if escaped { current.append(c); escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { result.append(current); current = ""; inString = false }
                else { current.append(c) }
            } else if c == "\"" { inString = true }
        }
        return result
    }

    // MARK: Project

    /// Plugin source files: C++ outside build output and tool folders.
    static func sourceFiles(in project: URL) -> [URL] {
        let skip: Set<String> = ["build", ".git", ".sdk-tools", "node_modules", "Plugin Skins", "Content", "dist"]
        let wanted: Set<String> = ["cpp", "cc", "cxx", "h", "hpp", "hh", "mm"]
        guard let walker = FileManager.default.enumerator(at: project, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles]) else { return [] }
        var files: [URL] = []
        for case let url as URL in walker {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if isDirectory { if skip.contains(url.lastPathComponent) { walker.skipDescendants() }; continue }
            if wanted.contains(url.pathExtension.lowercased()) { files.append(url) }
        }
        return files.sorted { $0.path < $1.path }
    }

    static func lintProject(_ project: URL) -> [ParamIssue] {
        sourceFiles(in: project).flatMap { url -> [ParamIssue] in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
            return lintSource(text, file: url.path.replacingOccurrences(of: project.path + "/", with: ""))
        }
    }
}
