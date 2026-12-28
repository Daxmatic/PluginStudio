import Foundation
import Testing
@testable import MPC_UI_Studio

struct ParamSourceTests {
    private let file = URL(filePath: "/tmp/x.cpp")
    private let source = """
    // floatParam("ignored", "Ignored", 0, 1, 0, "")
    addParam(mpc::floatParam("master", "Master", -40.0f, 6.0f, -6.0f, "dB", 1));  // main volume
    addParam(mpc::intParam("pattern", "Pattern", 1, 16, 1));
    addParam(mpc::choiceParam("character", "Character", {"WRM", "BRT", "STU"}, 1));
    addParam(mpc::boolParam("choke", "Hat Choke", true));
    for (int d = 0; d < 3; ++d) addParam(mpc::floatParam(ids[d].c_str(), names[d].c_str(), 0.0f, 100.0f, 50.0f, "%", 0));
    """

    private func decl(_ id: String) throws -> ParamSource.Declaration {
        try #require(ParamSource.declarations(in: source, file: file).first { $0.paramID == id })
    }

    @Test func findsEveryKindAndIgnoresCommentsAndComputedIds() throws {
        let all = ParamSource.declarations(in: source, file: file)
        #expect(all.count == 5)                                  // the commented one is not counted
        #expect(all.filter { $0.paramID != nil }.count == 4)     // the loop's id is computed
        let f = ParamSource.fields(of: try decl("master"))
        #expect(f.name == "Master" && f.unit == "dB" && f.min == "-40.0f" && f.max == "6.0f" && f.decimals == "1")
        #expect(ParamSource.fields(of: try decl("character")).choices == ["WRM", "BRT", "STU"])
    }

    @Test func editingChangesOnlyTheChosenArgumentsAndKeepsFormatting() throws {
        let d = try decl("master")
        var f = ParamSource.fields(of: d)
        f.name = "Main Out"; f.min = "-60"; f.unit = "dB"
        let out = try ParamSource.applying(f, to: d, in: source)
        #expect(out.contains("floatParam(\"master\", \"Main Out\", -60.0f, 6.0f, -6.0f, \"dB\", 1));  // main volume"))
        #expect(out.contains("// floatParam(\"ignored\""))
        // Everything outside that declaration is byte for byte the same.
        #expect(out.replacingOccurrences(of: "\"Main Out\", -60.0f", with: "\"Master\", -40.0f") == source)
    }

    @Test func aMissingUnitIsAppendedAndChoicesAreRewritten() throws {
        var d = try decl("pattern")
        var f = ParamSource.fields(of: d)
        #expect(f.unit == nil)
        f.unit = ""
        var out = try ParamSource.applying(f, to: d, in: source)
        #expect(out.contains("intParam(\"pattern\", \"Pattern\", 1, 16, 1, \"\")"))
        d = try decl("character")
        f = ParamSource.fields(of: d)
        f.choices = ["Warm", "Bright"]; f.defaultValue = "0"
        out = try ParamSource.applying(f, to: d, in: source)
        #expect(out.contains("choiceParam(\"character\", \"Character\", {\"Warm\", \"Bright\"}, 0)"))
    }

    @Test func badInputIsRefusedAndAChangedFileIsNotOverwritten() throws {
        let d = try decl("master")
        var f = ParamSource.fields(of: d)
        f.max = "loud"
        #expect(throws: ParamSource.EditError.self) { try ParamSource.applying(f, to: d, in: source) }
        f = ParamSource.fields(of: d); f.min = "10"
        #expect(throws: ParamSource.EditError.self) { try ParamSource.applying(f, to: d, in: source) }
        f = ParamSource.fields(of: d); f.name = "X"
        #expect(throws: ParamSource.EditError.self) { try ParamSource.applying(f, to: d, in: "// moved\n" + source) }
    }

    @Test func savingWritesTheFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "p-\(UUID().uuidString).cpp")
        try source.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let d = try #require(ParamSource.declarations(in: source, file: url).first { $0.paramID == "choke" })
        var f = ParamSource.fields(of: d); f.defaultValue = "false"; f.name = "Choke"
        try ParamSource.save(f, to: d)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("boolParam(\"choke\", \"Choke\", false)"))
    }
}
