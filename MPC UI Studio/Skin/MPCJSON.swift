//
//  MPCJSON.swift
//  MPC UI Studio
//
//  An order-preserving JSON engine built for the MPC scripted-UI format.
//
//  Why not JSONSerialization / Codable?  The MPC's TUI.json uses *duplicate*
//  keys on purpose (overlay widgets carry two consecutive "version" keys) and
//  its parser consumes keys in order.  Foundation's JSON APIs collapse
//  duplicates and lose ordering, which would silently produce files the MPC
//  refuses to load.  This engine keeps every member, in order, and keeps the
//  raw text of every number so values never drift (28.0 stays 28.0).
//

import Foundation

// MARK: - Value

nonisolated enum JSON: Equatable, Sendable {
    case null
    case bool(Bool)
    /// Raw numeric literal exactly as written, so round trips are lossless.
    case number(String)
    case string(String)
    case array([JSON])
    case object(JSONObject)

    // Convenience constructors
    static func int(_ value: Int) -> JSON { .number(String(value)) }
    static func double(_ value: Double) -> JSON {
        if value == value.rounded(), abs(value) < 1e15 {
            return .number(String(format: "%.1f", value))
        }
        return .number(String(value))
    }

    // Convenience readers
    var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
    var boolValue: Bool? { if case .bool(let b) = self { return b } else { return nil } }
    var arrayValue: [JSON]? { if case .array(let a) = self { return a } else { return nil } }
    var objectValue: JSONObject? { if case .object(let o) = self { return o } else { return nil } }
    var intValue: Int? {
        guard case .number(let raw) = self else { return nil }
        return Int(raw) ?? Double(raw).map { Int($0) }
    }
    var doubleValue: Double? {
        guard case .number(let raw) = self else { return nil }
        return Double(raw)
    }

    /// Object member lookup (first occurrence).
    subscript(key: String) -> JSON? {
        get { objectValue?[key] }
        set {
            guard case .object(var object) = self else { return }
            object[key] = newValue
            self = .object(object)
        }
    }

    /// Array element access.
    subscript(index: Int) -> JSON? {
        get {
            guard case .array(let a) = self, a.indices.contains(index) else { return nil }
            return a[index]
        }
        set {
            guard case .array(var a) = self, a.indices.contains(index), let newValue else { return }
            a[index] = newValue
            self = .array(a)
        }
    }
}

// MARK: - Object (ordered, duplicate-preserving)

nonisolated struct JSONObject: Equatable, Sendable {
    struct Member: Equatable, Sendable {
        var key: String
        var value: JSON
    }

    var members: [Member] = []

    init(_ members: [Member] = []) { self.members = members }

    /// Build from key/value pairs, keeping the given order.
    init(pairs: [(String, JSON)]) {
        members = pairs.map { Member(key: $0.0, value: $0.1) }
    }

    var keys: [String] { members.map(\.key) }

    /// First occurrence wins on read.  Writing replaces the first occurrence,
    /// appends when absent, and removes the first occurrence when set to nil.
    subscript(key: String) -> JSON? {
        get { members.first(where: { $0.key == key })?.value }
        set {
            if let index = members.firstIndex(where: { $0.key == key }) {
                if let newValue { members[index].value = newValue } else { members.remove(at: index) }
            } else if let newValue {
                members.append(Member(key: key, value: newValue))
            }
        }
    }

    /// Every value stored under `key` (for the duplicate "version" keys).
    func all(_ key: String) -> [JSON] { members.filter { $0.key == key }.map(\.value) }

    mutating func append(_ key: String, _ value: JSON) {
        members.append(Member(key: key, value: value))
    }
}

// MARK: - Paths

nonisolated enum JSONStep: Hashable, Sendable {
    case key(String)
    case index(Int)
}

typealias JSONPath = [JSONStep]

nonisolated extension JSON {
    func value(at path: ArraySlice<JSONStep>) -> JSON? {
        guard let step = path.first else { return self }
        let next: JSON?
        switch step {
        case .key(let k): next = self[k]
        case .index(let i): next = self[i]
        }
        return next?.value(at: path.dropFirst())
    }

    func value(at path: JSONPath) -> JSON? { value(at: path[...]) }

    /// Replace the value at `path`.  Returns false when the path does not exist.
    @discardableResult
    mutating func setValue(_ newValue: JSON, at path: JSONPath) -> Bool {
        setValue(newValue, at: path[...])
    }

    private mutating func setValue(_ newValue: JSON, at path: ArraySlice<JSONStep>) -> Bool {
        guard let step = path.first else { self = newValue; return true }
        let rest = path.dropFirst()
        switch (step, self) {
        case (.key(let k), .object(var object)):
            guard let index = object.members.firstIndex(where: { $0.key == k }) else {
                if rest.isEmpty { object.append(k, newValue); self = .object(object); return true }
                return false
            }
            var child = object.members[index].value
            // Release our reference so the child mutates in place (no COW copy).
            object.members[index].value = .null
            let ok = child.setValue(newValue, at: rest)
            object.members[index].value = child
            self = .object(object)
            return ok
        case (.index(let i), .array(var array)):
            guard array.indices.contains(i) else { return false }
            var child = array[i]
            array[i] = .null
            let ok = child.setValue(newValue, at: rest)
            array[i] = child
            self = .array(array)
            return ok
        default:
            return false
        }
    }

    /// Remove the array element or object member at `path`.
    @discardableResult
    mutating func removeValue(at path: JSONPath) -> Bool {
        guard let last = path.last else { return false }
        let parentPath = Array(path.dropLast())
        guard var parent = value(at: parentPath) else { return false }
        switch (last, parent) {
        case (.key(let k), .object(var o)):
            guard let i = o.members.firstIndex(where: { $0.key == k }) else { return false }
            o.members.remove(at: i)
            parent = .object(o)
        case (.index(let i), .array(var a)):
            guard a.indices.contains(i) else { return false }
            a.remove(at: i)
            parent = .array(a)
        default:
            return false
        }
        return setValue(parent, at: parentPath)
    }
}

// MARK: - Parser

nonisolated struct JSONParseError: Error, CustomStringConvertible, Sendable {
    let message: String
    let line: Int
    let column: Int
    var description: String { "JSON error at \(line):\(column): \(message)" }
}

nonisolated struct JSONParser {
    private let bytes: [UInt8]
    private var pos = 0

    private init(bytes: [UInt8]) { self.bytes = bytes }

    static func parse(_ data: Data) throws -> JSON {
        var parser = JSONParser(bytes: [UInt8](data))
        // Skip a UTF-8 byte-order mark if present.
        if parser.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { parser.pos = 3 }
        parser.skipWhitespace()
        let value = try parser.parseValue(depth: 0)
        parser.skipWhitespace()
        if parser.pos < parser.bytes.count { throw parser.error("Unexpected trailing content") }
        return value
    }

    static func parse(_ text: String) throws -> JSON { try parse(Data(text.utf8)) }

    private func error(_ message: String) -> JSONParseError {
        var line = 1, column = 1
        for b in bytes[0..<min(pos, bytes.count)] {
            if b == 0x0A { line += 1; column = 1 } else { column += 1 }
        }
        return JSONParseError(message: message, line: line, column: column)
    }

    private mutating func skipWhitespace() {
        while pos < bytes.count {
            switch bytes[pos] {
            case 0x20, 0x09, 0x0A, 0x0D: pos += 1
            default: return
            }
        }
    }

    private mutating func parseValue(depth: Int) throws -> JSON {
        guard depth < 512 else { throw error("Nesting too deep") }
        guard pos < bytes.count else { throw error("Unexpected end of input") }
        switch bytes[pos] {
        case UInt8(ascii: "{"): return try parseObject(depth: depth)
        case UInt8(ascii: "["): return try parseArray(depth: depth)
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): try expect("true"); return .bool(true)
        case UInt8(ascii: "f"): try expect("false"); return .bool(false)
        case UInt8(ascii: "n"): try expect("null"); return .null
        default: return try parseNumber()
        }
    }

    private mutating func expect(_ literal: String) throws {
        let utf8 = Array(literal.utf8)
        guard pos + utf8.count <= bytes.count, Array(bytes[pos..<pos + utf8.count]) == utf8 else {
            throw error("Expected \(literal)")
        }
        pos += utf8.count
    }

    private mutating func parseObject(depth: Int) throws -> JSON {
        pos += 1 // {
        var object = JSONObject()
        skipWhitespace()
        if pos < bytes.count, bytes[pos] == UInt8(ascii: "}") { pos += 1; return .object(object) }
        while true {
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == UInt8(ascii: "\"") else { throw error("Expected a string key") }
            let key = try parseString()
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == UInt8(ascii: ":") else { throw error("Expected ':'") }
            pos += 1
            skipWhitespace()
            let value = try parseValue(depth: depth + 1)
            object.append(key, value)
            skipWhitespace()
            guard pos < bytes.count else { throw error("Unterminated object") }
            if bytes[pos] == UInt8(ascii: ",") { pos += 1; continue }
            if bytes[pos] == UInt8(ascii: "}") { pos += 1; return .object(object) }
            throw error("Expected ',' or '}'")
        }
    }

    private mutating func parseArray(depth: Int) throws -> JSON {
        pos += 1 // [
        var array: [JSON] = []
        skipWhitespace()
        if pos < bytes.count, bytes[pos] == UInt8(ascii: "]") { pos += 1; return .array(array) }
        while true {
            skipWhitespace()
            array.append(try parseValue(depth: depth + 1))
            skipWhitespace()
            guard pos < bytes.count else { throw error("Unterminated array") }
            if bytes[pos] == UInt8(ascii: ",") { pos += 1; continue }
            if bytes[pos] == UInt8(ascii: "]") { pos += 1; return .array(array) }
            throw error("Expected ',' or ']'")
        }
    }

    private mutating func parseNumber() throws -> JSON {
        let start = pos
        while pos < bytes.count, isNumberByte(bytes[pos]) { pos += 1 }
        guard pos > start else { throw error("Unexpected character") }
        let raw = String(decoding: bytes[start..<pos], as: UTF8.self)
        guard Double(raw) != nil else { pos = start; throw error("Invalid number '\(raw)'") }
        return .number(raw)
    }

    private func isNumberByte(_ b: UInt8) -> Bool {
        switch b {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "+"),
             UInt8(ascii: "."), UInt8(ascii: "e"), UInt8(ascii: "E"): return true
        default: return false
        }
    }

    private mutating func parseString() throws -> String {
        pos += 1 // opening quote
        var buffer: [UInt8] = []
        while pos < bytes.count {
            let b = bytes[pos]
            switch b {
            case UInt8(ascii: "\""):
                pos += 1
                return String(decoding: buffer, as: UTF8.self)
            case UInt8(ascii: "\\"):
                pos += 1
                guard pos < bytes.count else { throw error("Unterminated escape") }
                let e = bytes[pos]
                pos += 1
                switch e {
                case UInt8(ascii: "\""): buffer.append(0x22)
                case UInt8(ascii: "\\"): buffer.append(0x5C)
                case UInt8(ascii: "/"): buffer.append(0x2F)
                case UInt8(ascii: "b"): buffer.append(0x08)
                case UInt8(ascii: "f"): buffer.append(0x0C)
                case UInt8(ascii: "n"): buffer.append(0x0A)
                case UInt8(ascii: "r"): buffer.append(0x0D)
                case UInt8(ascii: "t"): buffer.append(0x09)
                case UInt8(ascii: "u"):
                    var scalar = try parseHex4()
                    // Combine UTF-16 surrogate pairs.
                    if (0xD800..<0xDC00).contains(scalar),
                       pos + 1 < bytes.count, bytes[pos] == 0x5C, bytes[pos + 1] == UInt8(ascii: "u") {
                        pos += 2
                        let low = try parseHex4()
                        scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                    }
                    let unicode = Unicode.Scalar(scalar) ?? "\u{FFFD}"
                    buffer.append(contentsOf: Array(String(Character(unicode)).utf8))
                default:
                    throw error("Invalid escape")
                }
            default:
                buffer.append(b)
                pos += 1
            }
        }
        throw error("Unterminated string")
    }

    private mutating func parseHex4() throws -> UInt32 {
        guard pos + 4 <= bytes.count,
              let value = UInt32(String(decoding: bytes[pos..<pos + 4], as: UTF8.self), radix: 16) else {
            throw error("Invalid \\u escape")
        }
        pos += 4
        return value
    }
}

// MARK: - Writer

nonisolated enum JSONWriter {
    /// Pretty-print with the same layout the MPC's own skins use:
    /// 4-space indent, `"key": value`, one member or element per line.
    static func string(_ value: JSON, indent: String = "    ", trailingNewline: Bool = false) -> String {
        var out = ""
        out.reserveCapacity(1 << 16)
        write(value, level: 0, indent: indent, into: &out)
        if trailingNewline { out.append("\n") }
        return out
    }

    static func data(_ value: JSON, indent: String = "    ", trailingNewline: Bool = false) -> Data {
        Data(string(value, indent: indent, trailingNewline: trailingNewline).utf8)
    }

    private static func write(_ value: JSON, level: Int, indent: String, into out: inout String) {
        switch value {
        case .null: out.append("null")
        case .bool(let b): out.append(b ? "true" : "false")
        case .number(let raw): out.append(raw)
        case .string(let s): writeString(s, into: &out)
        case .array(let items):
            if items.isEmpty { out.append("[]"); return }
            out.append("[\n")
            for (i, item) in items.enumerated() {
                out.append(String(repeating: indent, count: level + 1))
                write(item, level: level + 1, indent: indent, into: &out)
                out.append(i < items.count - 1 ? ",\n" : "\n")
            }
            out.append(String(repeating: indent, count: level))
            out.append("]")
        case .object(let object):
            if object.members.isEmpty { out.append("{}"); return }
            out.append("{\n")
            for (i, member) in object.members.enumerated() {
                out.append(String(repeating: indent, count: level + 1))
                writeString(member.key, into: &out)
                out.append(": ")
                write(member.value, level: level + 1, indent: indent, into: &out)
                out.append(i < object.members.count - 1 ? ",\n" : "\n")
            }
            out.append(String(repeating: indent, count: level))
            out.append("}")
        }
    }

    private static func writeString(_ s: String, into out: inout String) {
        out.append("\"")
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out.append("\\\"")
            case "\\": out.append("\\\\")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            case "\t": out.append("\\t")
            case "\u{08}": out.append("\\b")
            case "\u{0C}": out.append("\\f")
            default:
                if scalar.value < 0x20 {
                    out.append(String(format: "\\u%04x", scalar.value))
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out.append("\"")
    }
}
