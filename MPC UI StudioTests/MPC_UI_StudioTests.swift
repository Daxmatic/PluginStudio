//
//  MPC_UI_StudioTests.swift
//  MPC UI StudioTests
//
//  Created by Daxmatic on 24/12/2026.
//

import Foundation
import Testing
@testable import MPC_UI_Studio

// MARK: - JSON engine

struct MPCJSONTests {

    @Test func duplicateKeysAreKeptInOrder() throws {
        let text = #"{"version": 2, "version": 1, "actions": []}"#
        let json = try JSONParser.parse(text)
        let object = try #require(json.objectValue)
        #expect(object.keys == ["version", "version", "actions"])
        #expect(object.all("version").compactMap(\.intValue) == [2, 1])
        // Reading by key returns the first occurrence.
        #expect(json["version"]?.intValue == 2)
    }

    @Test func numbersKeepTheirRawText() throws {
        let json = try JSONParser.parse("[28.0, 1, 0.5, -3, 1e3]")
        let output = JSONWriter.string(json)
        #expect(output.contains("28.0"))
        #expect(output.contains("1e3"))
        #expect(json[0]?.doubleValue == 28.0)
    }

    @Test func stringEscapesRoundTrip() throws {
        let original = "line1\nTab\t\"quoted\" \\ back é 🎛"
        let json = JSON.string(original)
        let reparsed = try JSONParser.parse(JSONWriter.string(json))
        #expect(reparsed.stringValue == original)
        let surrogate = try JSONParser.parse(#""🎛""#)
        #expect(surrogate.stringValue == "🎛")
    }

    @Test func pathSetAndRemove() throws {
        var json = try JSONParser.parse(#"{"a": [{"b": 1}, {"b": 2}]}"#)
        let didSet = json.setValue(.int(9), at: [.key("a"), .index(1), .key("b")])
        #expect(didSet)
        #expect(json.value(at: [.key("a"), .index(1), .key("b")])?.intValue == 9)
        let didRemove = json.removeValue(at: [.key("a"), .index(0)])
        #expect(didRemove)
        #expect(json["a"]?.arrayValue?.count == 1)
        let didSetMissing = json.setValue(.null, at: [.key("missing"), .index(0)])
        #expect(!didSetMissing)
    }

    @Test func rejectsBrokenInput() {
        #expect(throws: JSONParseError.self) { try JSONParser.parse("{\"a\": ") }
        #expect(throws: JSONParseError.self) { try JSONParser.parse("[1, 2,]x") }
    }
}

// MARK: - Round trip against a real shipped skin

private let fabricSkins = URL(fileURLWithPath:
    "/Users/dax/Development/projects/audio/mpc-plugins/AIR_Fabric_Select/Plugin Skins")

struct FabricRoundTripTests {

    private static var available: Bool {
        FileManager.default.fileExists(atPath: fabricSkins.appending(path: "TUI.json").path)
    }

    /// Counts every member of the tree, so a dropped duplicate key is caught.
    private func memberCount(_ json: JSON) -> Int {
        switch json {
        case .array(let a): return a.reduce(0) { $0 + memberCount($1) }
        case .object(let o): return o.members.reduce(0) { $0 + 1 + memberCount($1.value) }
        default: return 0
        }
    }

    @Test(.enabled(if: FabricRoundTripTests.available), arguments: ["TUI.json", "GUI.json", "Q-Links.json"])
    func structureSurvivesRoundTrip(file: String) throws {
        let data = try Data(contentsOf: fabricSkins.appending(path: file))
        let first = try JSONParser.parse(data)
        let second = try JSONParser.parse(JSONWriter.data(first))
        // Exact structural equality: same members, same order, same duplicates.
        #expect(first == second)
        #expect(memberCount(first) == memberCount(second))
    }

    @Test(.enabled(if: FabricRoundTripTests.available))
    func qlinksIsByteIdentical() throws {
        let data = try Data(contentsOf: fabricSkins.appending(path: "Q-Links.json"))
        let json = try JSONParser.parse(data)
        #expect(JSONWriter.data(json) == data)
    }

    @Test(.enabled(if: FabricRoundTripTests.available))
    func overlayDuplicateVersionKeysSurvive() throws {
        let data = try Data(contentsOf: fabricSkins.appending(path: "TUI.json"))
        let output = String(decoding: JSONWriter.data(try JSONParser.parse(data)), as: UTF8.self)
        let before = String(decoding: data, as: UTF8.self).components(separatedBy: "\"version\"").count
        let after = output.components(separatedBy: "\"version\"").count
        #expect(before == after)
    }
}
