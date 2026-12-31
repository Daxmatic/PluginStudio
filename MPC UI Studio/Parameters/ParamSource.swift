//
//  ParamSource.swift
//  MPC UI Studio
//
//  Finds a plugin's parameter declarations in its C++ source (floatParam, logParam, intParam,
//  choiceParam, boolParam) and rewrites individual arguments in place: name, unit, range, default,
//  decimals and choice lists. Everything else in the file, including comments and formatting, is left
//  exactly as it was. Ids are never changed (saved projects refer to them), and a declaration whose
//  arguments are computed (built in a loop, from variables) is reported but not editable.
//

import Foundation

nonisolated enum ParamSource {

    enum Kind: String, Sendable, CaseIterable {
        case float = "floatParam", log = "logParam", int = "intParam", choice = "choiceParam", bool = "boolParam"
        var isNumeric: Bool { self == .float || self == .log || self == .int }
    }

    struct Arg: Hashable, Sendable {
        var text: String
        /// Character offsets in the file, trimmed of surrounding whitespace.
        var range: Range<Int>
    }

    struct Declaration: Identifiable, Hashable, Sendable {
        var id: String { "\(file.path):\(open)" }
        let file: URL
        let kind: Kind
        let line: Int
        /// Offset of the opening parenthesis.
        let open: Int
        /// Offset of the closing parenthesis.
        let close: Int
        let args: [Arg]

        var paramID: String? { args.first.flatMap { ParamSource.literal($0.text) } }
    }

    /// What can be edited, as text. `nil` for a field means the declaration has no such argument or it is computed.
    struct Fields: Equatable, Sendable {
        var name: String?
        var unit: String?
        var min: String?
        var max: String?
        var defaultValue: String?
        var decimals: String?
        var choices: [String]?
    }

    // MARK: Finding declarations

    static func declarations(in text: String, file: URL) -> [Declaration] {
        let source = Array(ParamsChecker.maskComments(text))
        let original = Array(text)
        guard source.count == original.count else { return [] }
        var found: [Declaration] = []
        var i = 0
        while i < source.count {
            guard source[i].isLetter || source[i] == "_" else { i += 1; continue }
            var j = i
            while j < source.count, source[j].isLetter || source[j].isNumber || source[j] == "_" { j += 1 }
            let word = String(source[i..<j])
            i = j
            guard let kind = Kind(rawValue: word) else { continue }
            var k = j
            while k < source.count, source[k].isWhitespace { k += 1 }
            guard k < source.count, source[k] == "(", let close = matching(source, open: k) else { continue }
            let args = split(source, original, from: k + 1, to: close)
            let first = args.first?.text ?? ""
            // Skip function definitions ("ParamSpec floatParam(const char* id, …").
            if args.contains(where: { $0.text.contains("const ") || $0.text.contains("std::string ") })
                || (!first.contains("\"") && first.contains(" ") && !first.contains("(")) { continue }
            let line = source[0..<k].filter { $0 == "\n" }.count + 1
            found.append(Declaration(file: file, kind: kind, line: line, open: k, close: close, args: args))
        }
        return found
    }

    static func declarations(in project: URL) -> [Declaration] {
        ParamsChecker.sourceFiles(in: project).flatMap { url -> [Declaration] in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
            return declarations(in: text, file: url)
        }
    }

    // MARK: Reading fields

    /// `"text"` -> text (escapes resolved); nil when the argument is not a plain string literal.
    static func literal(_ arg: String) -> String? {
        let t = arg.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2, t.hasPrefix("\""), t.hasSuffix("\""), t.last == "\"" else { return nil }
        let parts = literalStrings(t)
        return parts.count == 1 ? parts[0] : nil
    }

    static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func fields(of d: Declaration) -> Fields {
        func arg(_ n: Int) -> String? { d.args.indices.contains(n) ? d.args[n].text : nil }
        var f = Fields()
        f.name = arg(1).flatMap(literal)
        switch d.kind {
        case .float, .log, .int:
            f.min = arg(2); f.max = arg(3); f.defaultValue = arg(4)
            f.unit = arg(5).flatMap(literal)
            f.decimals = arg(6)
        case .choice:
            if let list = arg(2), list.trimmingCharacters(in: .whitespaces).hasPrefix("{") { f.choices = literalStrings(list) }
            f.defaultValue = arg(3)
        case .bool:
            f.defaultValue = arg(2)
        }
        return f
    }

    static func literalStrings(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inString = false
        var escaped = false
        for c in text {
            if inString {
                if escaped { current.append(c); escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { inString = false; result.append(current); current = "" }
                else { current.append(c) }
            } else if c == "\"" { inString = true }
        }
        return result
    }

    // MARK: Writing fields

    enum EditError: LocalizedError {
        case stale, notANumber(String), badRange
        var errorDescription: String? {
            switch self {
            case .stale: "The source file changed since it was read. Reload and try again."
            case .notANumber(let v): "“\(v)” is not a number."
            case .badRange: "The minimum must be below the maximum."
            }
        }
    }

    /// The file text with `new` written over the arguments that differ from `old`.
    static func applying(_ new: Fields, to d: Declaration, in text: String) throws -> String {
        var chars = Array(text)
        // The declaration must still be where it was read.
        guard d.close < chars.count, chars[d.open] == "(", chars[d.close] == ")",
              d.args.allSatisfy({ String(chars[$0.range]) == $0.text }) else { throw EditError.stale }
        let old = fields(of: d)
        var edits: [(range: Range<Int>, text: String)] = []
        var appended: [String] = []

        func replace(_ n: Int, with value: String) {
            if d.args.indices.contains(n) { edits.append((d.args[n].range, value)) }
        }
        func number(_ text: String, like original: String?) throws -> String {
            var t = text.trimmingCharacters(in: .whitespaces)
            let core = t.hasSuffix("f") ? String(t.dropLast()) : t
            guard Double(core) != nil else { throw EditError.notANumber(text) }
            // Keep a float literal's "f" suffix the way the file writes it.
            // `-60f` is not valid C++, so a whole number gets ".0" before the suffix.
            if original?.hasSuffix("f") == true, !t.hasSuffix("f") {
                if !t.contains("."), !t.lowercased().contains("e") { t += ".0" }
                t += "f"
            }
            return t
        }

        if let value = new.name, value != old.name, old.name != nil { replace(1, with: quoted(value)) }

        switch d.kind {
        case .float, .log, .int:
            for (n, keyPath) in [(2, \Fields.min), (3, \Fields.max), (4, \Fields.defaultValue)] {
                if let value = new[keyPath: keyPath], value != old[keyPath: keyPath], let original = old[keyPath: keyPath] {
                    replace(n, with: try number(value, like: original))
                }
            }
            if let lo = Double((new.min ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "f "))),
               let hi = Double((new.max ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "f "))), lo >= hi { throw EditError.badRange }
            if let unit = new.unit, unit != old.unit {
                if old.unit != nil { replace(5, with: quoted(unit)) }
                else if d.args.count == 5 { appended.append(quoted(unit)) }
            }
            if let dec = new.decimals, dec != old.decimals, !dec.isEmpty {
                guard Int(dec.trimmingCharacters(in: .whitespaces)) != nil else { throw EditError.notANumber(dec) }
                if old.decimals != nil { replace(6, with: dec.trimmingCharacters(in: .whitespaces)) }
                else if d.args.count >= 6 { appended.append(dec.trimmingCharacters(in: .whitespaces)) }
                else if d.args.count == 5 { appended.append(contentsOf: [quoted(new.unit ?? ""), dec.trimmingCharacters(in: .whitespaces)]) }
            }
        case .choice:
            if let list = new.choices, list != old.choices, old.choices != nil {
                replace(2, with: "{" + list.map(quoted).joined(separator: ", ") + "}")
            }
            if let value = new.defaultValue, value != old.defaultValue, old.defaultValue != nil {
                guard Int(value.trimmingCharacters(in: .whitespaces)) != nil else { throw EditError.notANumber(value) }
                replace(3, with: value.trimmingCharacters(in: .whitespaces))
            }
        case .bool:
            if let value = new.defaultValue, value != old.defaultValue, old.defaultValue != nil {
                let t = value.trimmingCharacters(in: .whitespaces)
                guard ["true", "false"].contains(t) else { throw EditError.notANumber(value) }
                replace(2, with: t)
            }
        }

        if !appended.isEmpty, let last = d.args.last {
            edits.append((last.range.upperBound..<last.range.upperBound, ", " + appended.joined(separator: ", ")))
        }
        for edit in edits.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            chars.replaceSubrange(edit.range, with: Array(edit.text))
        }
        return String(chars)
    }

    /// Rewrite one declaration in its file.
    static func save(_ new: Fields, to d: Declaration) throws {
        let text = try String(contentsOf: d.file, encoding: .utf8)
        let updated = try applying(new, to: d, in: text)
        if updated != text { try updated.write(to: d.file, atomically: true, encoding: .utf8) }
    }

    // MARK: Scanning helpers

    private static func matching(_ s: [Character], open: Int) -> Int? {
        var depth = 0, i = open
        var inString = false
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

    /// Top-level arguments between `from` and `to`, with trimmed offsets.
    private static func split(_ s: [Character], _ original: [Character], from: Int, to: Int) -> [Arg] {
        var args: [Arg] = []
        var start = from, depth = 0, i = from
        var inString = false
        func finish(_ end: Int) {
            var a = start, b = end
            while a < b, s[a].isWhitespace { a += 1 }
            while b > a, s[b - 1].isWhitespace { b -= 1 }
            if a < b || !args.isEmpty { args.append(Arg(text: String(original[a..<b]), range: a..<b)) }
        }
        while i < to {
            let c = s[i]
            if inString {
                if c == "\\" { i += 2; continue }
                if c == "\"" { inString = false }
            } else if c == "\"" { inString = true }
            else if "({[".contains(c) { depth += 1 }
            else if ")}]".contains(c) { depth -= 1 }
            else if c == ",", depth == 0 { finish(i); start = i + 1 }
            i += 1
        }
        finish(to)
        return args.filter { !$0.text.isEmpty }
    }
}
