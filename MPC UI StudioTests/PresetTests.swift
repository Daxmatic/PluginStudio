import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct PresetTests {

    @Test func setAllFillsEveryParameterFromTheBaseThenTheDefaults() {
        let root = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-setall-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        var cutoff = PluginParameter(index: 0, name: "Cutoff", stringID: "cutoff", kind: .float); cutoff.defaultValue = 1200
        var wave = PluginParameter(index: 1, name: "Wave", stringID: "wave", kind: .choice, choices: ["Sine", "Saw"]); wave.defaultValue = 1
        let sync = PluginParameter(index: 2, name: "Sync", stringID: "sync", kind: .bool)
        var octave = PluginParameter(index: 3, name: "Octave", stringID: "oct", kind: .int); octave.defaultValue = 2
        let params = ParameterTable(parameters: [cutoff, wave, sync, octave])
        let bank = PresetBank(project: root)
        bank.entries = [PresetEntry(name: "Init", number: 0, values: [PresetValue(id: "cutoff", value: .double(500))])]
        let added = bank.add(after: 0)
        bank.update(added.id) { $0.base = "Init"; $0.values = [PresetValue(id: "oct", value: .int(4))] }
        #expect(bank.setAllParameters(of: added.id, params: params) == 3)
        let values = Dictionary(uniqueKeysWithValues: (bank.entries.last?.values ?? []).map { ($0.id, $0.value) })
        #expect(values["oct"] == .int(4))          // its own value is kept
        #expect(values["cutoff"] == .double(500))  // from the preset it is based on
        #expect(values["wave"] == .string("Saw"))  // the default, as the choice's label
        #expect(values["sync"] == .bool(false))
        // Nothing left to add the second time.
        #expect(bank.setAllParameters(of: added.id, params: params) == 0)
    }


    @Test func importedPresetsWithoutAFolderGetTheDefaultOne() {
        let root = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-import-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let bank = PresetBank(project: root)
        bank.entries = [PresetEntry(name: "Init", number: 0),
                        PresetEntry(name: "My Pad"),
                        PresetEntry(name: "Wobble", group: "A", folder: "Bass")]
        // Only the presets from the import on, and only those with no folder of their own.
        #expect(bank.placeImported(from: 1, group: "Live", folder: "My-Sounds") == 1)
        #expect(bank.entries[0].folder.isEmpty)
        #expect(bank.entries[1].group == "Live" && bank.entries[1].folder == "My Sounds")
        #expect(bank.entries[2].group == "A" && bank.entries[2].folder == "Bass")
        // A group needs a folder: with none, nothing is changed.
        bank.entries.append(PresetEntry(name: "Keys"))
        #expect(bank.placeImported(from: 3, group: "Live", folder: "") == 0)
        #expect(bank.entries[3].group.isEmpty)
    }


    private func project() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "presets-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func params() -> ParameterTable {
        var cutoff = PluginParameter(index: 0, name: "Cutoff"); cutoff.stringID = "cutoff"; cutoff.kind = .float
        cutoff.minValue = 20; cutoff.maxValue = 20000
        var wave = PluginParameter(index: 1, name: "Wave"); wave.stringID = "wave"; wave.kind = .choice
        wave.choices = ["Sine", "Saw", "Square"]
        return ParameterTable(parameters: [cutoff, wave])
    }

    @Test func fileNamesFollowTheMPCRules() {
        let entries = [
            PresetEntry(name: "Init", number: 0),
            PresetEntry(name: "Fat Bass", folder: "Bass"),
            PresetEntry(name: "Bright Pluck", group: "Factory", folder: "Plucks", number: 20),
            PresetEntry(name: "Hi-Hat")
        ]
        #expect(PresetRules.fileNames(for: entries) == [
            "000-Init.xpl", "001-Bass-Fat Bass.xpl", "020-Factory-Plucks-Bright Pluck.xpl", "021-Hi Hat.xpl"])
    }

    @Test func numbersWidenPastNineHundredNinetyNine() {
        let entries = [PresetEntry(name: "A", number: 0), PresetEntry(name: "B", number: 1000)]
        #expect(PresetRules.fileNames(for: entries) == ["0000-A.xpl", "1000-B.xpl"])
    }

    @Test func theBankRoundTripsAndKeepsWhatItDoesNotEdit() throws {
        let root = project()
        let file = PresetBank.fileURL(in: root)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("""
        {"note": "kept", "presets": [
          {"name": "Init", "number": 0},
          {"folder": "Bass", "name": "Fat Bass", "values": {"cutoff": 900.0, "wave": "Saw"}, "tag": 7}
        ]}
        """.utf8).write(to: file)
        let bank = PresetBank(project: root)
        #expect(bank.entries.count == 2)
        #expect(bank.entries[1].values.map(\.id) == ["cutoff", "wave"])
        bank.update(bank.entries[0].id) { $0.name = "Basic Saw" }
        try bank.save()

        let again = PresetBank(project: root)
        #expect(again.entries[0].name == "Basic Saw")
        #expect(again.entries[1].extra.first?.key == "tag")
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("\"note\""))
    }

    @Test func checksCatchWhatTheMPCWouldTripOn() {
        let entries = [
            PresetEntry(name: "Init", number: 3),
            PresetEntry(name: "Bad: name", group: "G"),
            PresetEntry(name: "Wide", values: [PresetValue(id: "cutoff", value: .double(99999)),
                                               PresetValue(id: "wave", value: .string("Tri")),
                                               PresetValue(id: "cutof", value: .double(1))])
        ]
        let messages = PresetRules.check(entries, params: params(), pluginHasPrograms: true).map(\.message)
        #expect(messages.contains { $0.contains("addProgram") })
        #expect(messages.contains { $0.contains("number 0") })
        #expect(messages.contains { $0.contains("file name cannot have") })
        #expect(messages.contains { $0.contains("group but no folder") })
        #expect(messages.contains { $0.contains("outside its range") })
        #expect(messages.contains { $0.contains("not a choice") })
        #expect(messages.contains { $0.contains("not a parameter id") && $0.contains("Did you mean “cutoff”") })
    }

    @Test func aCleanBankHasNoIssues() {
        let entries = [
            PresetEntry(name: "Init", number: 0),
            PresetEntry(name: "Saw Lead", folder: "Leads", base: "Init",
                        values: [PresetValue(id: "wave", value: .string("Saw")), PresetValue(id: "cutoff", value: .double(900))])
        ]
        #expect(PresetRules.check(entries, params: params(), pluginHasPrograms: false).isEmpty)
    }

    @Test func detectsBuiltInPrograms() throws {
        let root = project()
        #expect(!PresetTools.pluginHasBuiltInPrograms(in: root))
        try Data("PluginX() { addProgram(\"Init\", {0.5f}); }".utf8).write(to: root.appending(path: "plugin.cpp"))
        #expect(PresetTools.pluginHasBuiltInPrograms(in: root))
    }
}
