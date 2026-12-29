import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

struct ParamsCheckerTests {

    // MARK: Source lint

    @Test func missingUnitIsAnError() {
        let source = """
        addParam(mpc::floatParam("vol", "Volume", -40.0f, 6.0f, -8.0f));
        addParam(mpc::logParam("cutoff", "Cutoff", 20, 18000, 1000, "Hz", 0));
        addParam(intParam("steps", "Steps", 1, 16, 8));
        addParam(floatParam("mix", "Mix", 0, 1, 0.5f, "", 2));
        """
        let issues = ParamsChecker.lintSource(source, file: "Plugin.cpp")
        #expect(issues.count == 2)
        #expect(issues.allSatisfy { $0.severity == .error })
        #expect(issues[0].location == "Plugin.cpp:1")
        #expect(issues[0].message.contains("vol"))
        #expect(issues[1].location == "Plugin.cpp:3")
    }

    @Test func commentsAndDeclarationsAreIgnored() {
        let source = """
        // addParam(floatParam("old", "Old", 0, 1, 0));
        /* floatParam("gone", "Gone", 0, 1, 0) */
        inline ParamSpec floatParam(const char* id, const char* name, float lo, float hi, float def);
        addParam(floatParam("ok", "Ok", 0, 1, 0.5f, "%", 0));
        """
        #expect(ParamsChecker.lintSource(source, file: "a.h").isEmpty)
    }

    @Test func commasInsideListsAndStringsDoNotMiscountArguments() {
        let source = #"""
        addParam(floatParam("a,b", "A, B", clamp(0, 1), std::max(2, 3), 1.0f, "dB", 1));
        addParam(choiceParam("mode", "Mode", {"LP", "BP", "HP"}, 0));
        addParam(choiceParam("one", "One", {"Only"}, 0));
        addParam(choiceParam("same", "Same", {"X", "X"}, 0));
        """#
        let issues = ParamsChecker.lintSource(source, file: "p.cpp")
        #expect(issues.count == 2)
        #expect(issues.allSatisfy { $0.message.contains("two distinct options") })
    }

    // MARK: Data

    private func parameter(_ pairs: [(String, JSON)]) -> JSON { .object(JSONObject(pairs: pairs)) }

    private func data(_ params: [JSON]) -> JSON {
        .object(JSONObject(pairs: [("params", .array(params))]))
    }

    private func float(index: Int, id: String = "p", name: String = "P", unit: String = "Hz", min: Double = 0, max: Double = 1,
                       value: Double = 0.5, log: Bool = false) -> JSON {
        parameter([("index", .int(index)), ("id", .string(id)), ("name", .string(name)), ("unit", .string(unit)),
                   ("kind", .string("float")), ("min", .double(min)), ("max", .double(max)), ("default", .double(value)),
                   ("skew", .int(1)), ("log", .bool(log)), ("choices", .array([]))])
    }

    @Test func cleanDataPasses() {
        #expect(ParamsChecker.checkData(data([float(index: 0), float(index: 1, id: "q", name: "Q")])).filter { $0.severity == .error }.isEmpty)
    }

    @Test func detectsBrokenLimitsAndIDs() {
        let issues = ParamsChecker.checkData(data([
            float(index: 0, id: "", name: "No id"),
            float(index: 1, id: "dup", name: "A"),
            float(index: 2, id: "dup", name: "B"),
            float(index: 3, id: "rev", name: "Reversed", min: 10, max: 5, value: 7),
            float(index: 4, id: "out", name: "Outside", min: 0, max: 1, value: 4),
            float(index: 5, id: "log0", name: "Log", min: 0, max: 100, value: 10, log: true)
        ])).filter { $0.severity == .error }.map(\.message)
        #expect(issues.contains { $0.contains("no id") })
        #expect(issues.contains { $0.contains("already used") })
        #expect(issues.contains { $0.contains("must be below") })
        #expect(issues.contains { $0.contains("outside") })
        #expect(issues.contains { $0.contains("min above 0") })
    }

    @Test func choicesNeedTwoDistinctOptions() {
        func choice(_ options: [String]) -> JSON {
            parameter([("index", .int(0)), ("id", .string("c")), ("name", .string("C")), ("kind", .string("choice")),
                       ("default", .int(0)), ("choices", .array(options.map { .string($0) }))])
        }
        #expect(ParamsChecker.checkData(data([choice(["A"])])).contains { $0.severity == .error })
        #expect(ParamsChecker.checkData(data([choice(["A", "A"])])).contains { $0.severity == .error })
        #expect(!ParamsChecker.checkData(data([choice(["A", "B"])])).contains { $0.severity == .error })
    }

    @Test func missingUnitIsOnlyANoteInData() {
        let issues = ParamsChecker.checkData(data([float(index: 0, unit: "")]))
        #expect(issues.contains { $0.severity == .note && $0.message.contains("unit") })
        #expect(!issues.contains { $0.severity == .error })
    }

    @Test func enrichComputesNormalisedDefaults() throws {
        let enriched = ParamsChecker.enrich(data([
            float(index: 0, min: -40, max: 6, value: -6),
            float(index: 1, min: 30, max: 120, value: 50, log: true)
        ]))
        let list = try #require(enriched["params"]?.arrayValue)
        #expect(abs((list[0]["defaultNormalised"]?.doubleValue ?? 0) - 0.73913) < 0.0001)
        #expect(abs((list[1]["defaultNormalised"]?.doubleValue ?? 0) - 0.368483) < 0.0001)
        #expect(list[0]["defaultPlain"]?.doubleValue == -6)
    }

    // MARK: Real plugin

    nonisolated private static let shippedParams = URL(fileURLWithPath: "/Users/dax/Development/projects/audio/mpc-plugins/Biatch/build/params.full.json")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: ParamsCheckerTests.shippedParams.path),
                   "The Biatch plugin build is not on this machine"))
    func shippedPluginDataParsesWithoutErrors() throws {
        let url = Self.shippedParams
        let json = try JSONParser.parse(try Data(contentsOf: url))
        #expect(ParamsChecker.checkData(json).filter { $0.severity == .error }.isEmpty)
        // Normalised defaults computed here agree with the ones the skill's script wrote.
        let enriched = ParamsChecker.enrich(json)
        for (a, b) in zip(json["params"]?.arrayValue ?? [], enriched["params"]?.arrayValue ?? []) {
            guard let expected = a["defaultNormalised"]?.doubleValue, let got = b["defaultNormalised"]?.doubleValue else { continue }
            #expect(abs(expected - got) < 0.0005, "parameter \(a["index"]?.intValue ?? -1)")
        }
    }
}

struct MissingUnitFixTests {
    @Test func aMissingUnitGetsAnExplicitEmptyOneAndTheCheckPasses() {
        let source = """
        addParam(mpc::intParam("pattern", "Pattern", 1, 16, 1));          // count
        addParam(mpc::floatParam("master", "Master", -40.0f, 6.0f, -6.0f, "dB", 1));
        addParam(mpc::floatParam(
            "lvl", "Level", 0.0f, 100.0f, 50.0f
        ));
        """
        let fixed = ParamsChecker.addingMissingUnits(to: source)
        #expect(fixed.count == 2)
        #expect(fixed.text.contains("intParam(\"pattern\", \"Pattern\", 1, 16, 1, \"\")"))
        #expect(fixed.text.contains("\"dB\", 1)"))
        #expect(ParamsChecker.lintSource(fixed.text, file: "a.cpp").isEmpty)
        #expect(ParamsChecker.addingMissingUnits(to: fixed.text).count == 0)
    }
}

struct QLinksTests {
    @Test func theKnobBesideAControlEditsIt() {
        // Q-Link 13 is top-left, 16 top-right, 1 bottom-left, 4 bottom-right.
        #expect(QLinks.physicalRows.flatMap { $0 }.sorted() == Array(1...16))
        #expect(QLinks.groupBounds(rows: false).count == 4 && QLinks.groupBounds(rows: true).count == 4)
        #expect(QLinks.groupBounds(rows: true)[0] == "13 35 1254 127")
        #expect(QLinks.groupBounds(rows: false)[1] == "333 35 298 579")
    }

    @Test func aBlankFileHasEveryPageAndAllSixteenKnobs() {
        let q = QLinks.blank(for: [])
        #expect(q["version"]?.intValue == 4)
        #expect(q["Program Mode Q-Links"]?["Q-Link 16"]?.intValue == 15)
    }
}

@MainActor
struct QLinksEditingTests {
    nonisolated private static let drum = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/MPC Vintage Drum")
    nonisolated private static let have = PluginProject(root: drum).generatedSkinFolder != nil

    @Test(.enabled(if: QLinksEditingTests.have))
    func directionAssignmentsAndMatchingAreOneUndoStepEachAndSurviveSaving() throws {
        let built = try #require(PluginProject(root: Self.drum).generatedSkinFolder)
        let target = FileManager.default.temporaryDirectory.appending(path: "ql-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: built, to: target)
        defer { try? FileManager.default.removeItem(at: target) }
        let skin = try SkinDocument.open(target)
        let tab = try #require(skin.tabs.first)
        let original = try #require(skin.qlinkAssignments(for: tab))

        skin.setQLinkDirection(.row, for: tab)
        #expect(skin.qlinkDirection(for: skin.tabs[0]) == .row)
        #expect(skin.tabs[0].qlinkBounds.count == 4 && skin.tabs[0].qlinkBounds[0].width > 1000)

        skin.setQLink(1, to: 5, for: skin.tabs[0])
        #expect(skin.qlinkAssignments(for: skin.tabs[0])?[0] == 5)
        skin.swapQLinks(1, 2, for: skin.tabs[0])
        #expect(skin.qlinkAssignments(for: skin.tabs[0])?[1] == 5)

        try skin.save()
        let reopened = try SkinDocument.open(target)
        #expect(reopened.qlinkAssignments(for: reopened.tabs[0])?[1] == 5)
        #expect(reopened.qlinkDirection(for: reopened.tabs[0]) == .row)

        skin.undo(); skin.undo(); skin.undo()
        #expect(skin.qlinkAssignments(for: skin.tabs[0]) == original)
        #expect(skin.qlinkDirection(for: skin.tabs[0]) != .row)
    }
}
