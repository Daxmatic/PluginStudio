import Foundation
import Testing
@testable import MPC_UI_Studio

struct ControllerGeneratorTests {

    /// A small controller exercising every family: direct, script, continuous and LEDs.
    static func sample() -> ControllerProject {
        var p = ControllerProject()
        p.device = "My Controller"
        p.manufacturer = "My Company"
        p.scriptName = "myController"
        p.inputs = [ControllerPort("My Controller", "My Controller MIDI 1")]
        p.outputs = [ControllerPort("My Controller", "My Controller MIDI 1")]
        p.bindings = [
            ControlBinding(label: "Play", trigger: .init(kind: .note, number: 91), action: .transport(.play)),
            ControlBinding(label: "Stop", trigger: .init(kind: .note, number: 92), action: .transport(.stop)),
            ControlBinding(label: "Record", trigger: .init(kind: .note, number: 93), action: .transport(.record)),
            ControlBinding(label: "Tap Tempo", trigger: .init(kind: .note, number: 94), action: .control("Tap Tempo")),
            ControlBinding(label: "Fader 1", trigger: .init(kind: .cc, number: 48), action: .trackVolume(1)),
            ControlBinding(label: "Encoder 1", trigger: .init(kind: .cc, number: 16), action: .qlinkRelative(1)),
            ControlBinding(label: "Knob 1", trigger: .init(kind: .cc, number: 20), action: .qlinkAbsolute(5)),
            ControlBinding(label: "Pad 1", trigger: .init(kind: .note, channel: 10, number: 36), action: .mpcPad(1)),
            ControlBinding(label: "Mute 1", trigger: .init(kind: .note, number: 60), action: .trackMute(1)),
            ControlBinding(label: "Solo 1", trigger: .init(kind: .cc, number: 70), action: .trackSolo(1)),
        ]
        p.leds = [
            LEDRule(label: "Play", state: .playing, light: .init(kind: .note, number: 91)),
            LEDRule(label: "Record", state: .recording, light: .init(kind: .note, number: 93)),
        ]
        return p
    }

    // MARK: .ini

    @Test func iniHasTheRequiredShape() {
        let out = ControllerGenerator.generate(Self.sample())
        let lines = out.ini.split(separator: "\n").map(String.init).filter { !$0.hasPrefix(";") }
        #expect(lines == [
            "[info]", "device=My Controller", "manufacturer=My Company",
            "input=My Controller,My Controller MIDI 1",
            "output=My Controller,My Controller MIDI 1",
            "script=myController.lua", "scriptVersion=1.0",
        ])
        #expect(!out.ini.contains("checksum"))
    }

    @Test func portNamesAreTrimmedAndOnePortPerLine() {
        var p = Self.sample()
        p.inputs = [ControllerPort(" Dev A ", "Dev A MIDI 1 "), ControllerPort("Dev B")]
        p.outputs = [ControllerPort("Out 1"), ControllerPort("Out 2")]
        let out = ControllerGenerator.generate(p)
        #expect(out.ini.contains("input=Dev A,Dev A MIDI 1\n"))
        #expect(out.ini.contains("input=Dev B\n"))
        // The order of the output lines is the port index.
        let outs = out.ini.split(separator: "\n").filter { $0.hasPrefix("output=") }
        #expect(outs == ["output=Out 1", "output=Out 2"])
    }

    @Test func missingManufacturerIsAWarningNotAnError() {
        var p = Self.sample()
        p.manufacturer = ""
        let issues = ControllerGenerator.validate(p)
        #expect(issues.contains { $0.severity == .warning && $0.message.contains("manufacturer") })
        #expect(!ControllerGenerator.generate(p).hasErrors)
        #expect(!ControllerGenerator.generate(p).ini.contains("manufacturer="))
    }

    @Test func commaInPortNameIsAnError() {
        var p = Self.sample()
        p.inputs = [ControllerPort("A, B")]
        let issues = ControllerGenerator.validate(p)
        #expect(issues.contains { $0.severity == .error && $0.message.contains("comma") })
        #expect(!ControllerGenerator.generate(p).ini.contains("A, B"))
    }

    @Test func moreThanEightPortsIsAnError() {
        var p = Self.sample()
        p.outputs = (1...9).map { ControllerPort("Out \($0)") }
        #expect(ControllerGenerator.validate(p).contains { $0.severity == .error && $0.message.contains("At most 8") })
    }

    // MARK: Names

    @Test func scriptNameRules() {
        #expect(ControllerGenerator.isValidScriptName("myController"))
        #expect(ControllerGenerator.isValidScriptName("xone_k3"))
        #expect(!ControllerGenerator.isValidScriptName("MyController"))
        #expect(!ControllerGenerator.isValidScriptName("3dpad"))
        #expect(!ControllerGenerator.isValidScriptName("my controller"))
        #expect(!ControllerGenerator.isValidScriptName("mpc"))
        #expect(!ControllerGenerator.isValidScriptName("string"))
        #expect(ControllerProject.scriptName(for: "Xone:K3") == "xoneK3")
        #expect(ControllerProject.scriptName(for: "My Controller") == "myController")
        #expect(ControllerProject.scriptName(for: "***") == "controller")
    }

    // MARK: Lua structure

    @Test func luaHasAllSevenCallbacksAndMirrorsLoadInUnload() {
        let lua = ControllerGenerator.generate(Self.sample()).lua
        for callback in ["HandleMIDINoteOn", "HandleMIDINoteOff", "HandleMIDICC", "HandleMIDISysex", "HandleTimer", "OnLoad", "OnUnload"] {
            #expect(lua.contains("function myController.\(callback)("), "missing \(callback)")
        }
        // Every Add… in OnLoad has its Remove… in OnUnload.
        for (add, remove) in [("AddNoteToScript", "RemoveNoteToScript"), ("AddCCToScript", "RemoveCCToScript"),
                              ("AddNoteToControl", "RemoveNoteToControl"), ("AddInfiniteCCToQLink", "RemoveInfiniteCCToQLink"),
                              ("AddAbsoluteCCToQLink", "RemoveAbsoluteCCToQLink"), ("AddNoteToMpcPad", "RemoveNoteToMpcPad"),
                              ("AddNoteToTrackMute", "RemoveNoteToTrackMute")] {
            #expect(lua.components(separatedBy: add + "(").count == lua.components(separatedBy: remove + "(").count, "\(add)/\(remove)")
        }
        // Every listen has a stopListening.
        #expect(lua.components(separatedBy: ":listen(").count == lua.components(separatedBy: ":stopListening(").count)
    }

    @Test func channelsAreZeroBasedAndPadIndexIsZeroBased() {
        let lua = ControllerGenerator.generate(Self.sample()).lua
        #expect(lua.contains("local channel1 = 0;"))
        #expect(lua.contains("local channel10 = 9;"))
        #expect(lua.contains("AddNoteToMpcPad(channel10, pad1Note, 0);"))
        #expect(lua.contains("AddAbsoluteCCToQLink(channel1, knob1CC, 4);"))
        #expect(lua.contains("trackAt(0)"))
    }

    @Test func continuousValuesAreNormalisedAndTracksBoundsChecked() {
        let lua = ControllerGenerator.generate(Self.sample()).lua
        #expect(lua.contains("track.Volume.value = value / 127;"))
        #expect(lua.contains("if index < mpc.tracks.normalTracks.Count.value then"))
    }

    @Test func ccButtonsActOnPressOnly() {
        let lua = ControllerGenerator.generate(Self.sample()).lua
        #expect(lua.contains("if value > 0 then"))
    }

    @Test func nothingTouchesMPCAtFileScope() {
        let lua = ControllerGenerator.generate(Self.sample()).lua
        // The only top-level statements are `local …` definitions and function/table bodies.
        let top = lua.split(separator: "\n", omittingEmptySubsequences: true).filter { !$0.hasPrefix(" ") && !$0.hasPrefix("-") }
        for line in top {
            #expect(!line.contains("mpc.") || line.hasPrefix("local function") || line.hasPrefix("function"), "\(line)")
        }
    }

    // MARK: LEDs

    @Test func ledListenersSyncAndTurnOff() {
        let lua = ControllerGenerator.generate(Self.sample()).lua
        #expect(lua.contains("mpc.sequencer.Playing:listen(updatePlayingLights, deviceName);"))
        #expect(lua.contains("updatePlayingLights(mpc.sequencer.Playing.value);"))
        #expect(lua.contains("mpc.sequencer.RecordState:listen(updateRecordingLights, deviceName);"))
        #expect(lua.contains("local on = value ~= 0;"))
        #expect(lua.contains("myController.midiOut.SendMIDINoteOn(channel1, playLightNote, playLightNoteOff, outPort1);"))
    }

    @Test func twoLightsOnOneStateShareAListener() {
        var p = Self.sample()
        p.leds.append(LEDRule(label: "Play 2", state: .playing, light: .init(kind: .cc, number: 5), onValue: 100, offValue: 10))
        let lua = ControllerGenerator.generate(p).lua
        #expect(lua.components(separatedBy: "mpc.sequencer.Playing:listen(").count == 2)
        #expect(lua.contains("SendMIDICC(channel1, play2LightCC,"))
    }

    // MARK: Validation

    @Test func wrongMessageTypeAndDuplicatesAreErrorsAndRowsAreSkipped() {
        var p = Self.sample()
        p.bindings.append(ControlBinding(label: "Bad fader", trigger: .init(kind: .note, number: 1), action: .trackVolume(2)))
        p.bindings.append(ControlBinding(label: "Dupe", trigger: .init(kind: .note, number: 91), action: .transport(.stop)))
        p.bindings.append(ControlBinding(label: "Far track", trigger: .init(kind: .cc, number: 99), action: .trackVolume(200)))
        let out = ControllerGenerator.generate(p)
        #expect(out.issues.filter { $0.severity == .error }.count == 3)
        #expect(!out.lua.contains("badFader"))
        #expect(!out.lua.contains("dupe"))
        #expect(!out.lua.contains("farTrack"))
    }

    @Test func ledNeedsAnExistingOutputPort() {
        var p = Self.sample()
        p.leds[0].outputIndex = 3
        let out = ControllerGenerator.generate(p)
        #expect(out.hasErrors)
        #expect(!out.lua.contains("playLight"))
    }

    @Test func duplicateLabelsGetUniqueConstants() {
        var p = ControllerProject()
        p.inputs = [ControllerPort("X")]; p.outputs = [ControllerPort("X")]
        p.bindings = [
            ControlBinding(label: "Pad", trigger: .init(kind: .note, number: 36), action: .mpcPad(1)),
            ControlBinding(label: "Pad", trigger: .init(kind: .note, number: 37), action: .mpcPad(2)),
        ]
        let lua = ControllerGenerator.generate(p).lua
        #expect(lua.contains("local padNote = 36;"))
        #expect(lua.contains("local padNote2 = 37;"))
    }

    @Test func everyControlNameIsAcceptedAndUnknownIsNot() {
        #expect(ControllerAction.control("Tap Tempo").isInRange)
        #expect(!ControllerAction.control("Play").isInRange)   // transport is not a control name
        #expect(ControllerAction.controlNames.count == Set(ControllerAction.controlNames).count)
    }

    // MARK: Saving

    @Test func projectRoundTripsThroughJSON() throws {
        let p = Self.sample()
        let data = try JSONEncoder().encode(p)
        #expect(try JSONDecoder().decode(ControllerProject.self, from: data) == p)
    }

    @Test func unknownActionIsRejectedWhenLoading() {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001","label":"x","trigger":{"kind":"note","channel":1,"number":1},"action":"bogus:1"}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ControlBinding.self, from: Data(json.utf8)) }
    }

    // MARK: SDK checker (skipped when the SDK isn't on this Mac)

    @Test func checkerOutputIsParsed() {
        let r = ControllerChecker.parse("""
        NOTE: Lua syntax check ran (/x/luac, Lua 5.5.1): passed
        WARNING: /x/luac is Lua 5.5.1, not Lua 5.4; its syntax check may not match MPC
        WARNING: unknown member mpc.foo
        ERROR: bad
        1 error(s), 1 warning(s)
        """)
        #expect(r.errors == ["bad"])
        #expect(r.warnings == ["unknown member mpc.foo"])
        #expect(r.notes.count == 2)
    }

    @Test func generatedScriptPassesTheSDKChecker() async throws {
        let sdk = URL(fileURLWithPath: NSHomeDirectory() + "/Development/sdks/mpc-sdk")
        try #require(FileManager.default.fileExists(atPath: ControllerChecker.scriptURL(sdk: sdk).path), "MPC SDK not installed here")
        let result = await ControllerChecker.check(ControllerGenerator.generate(Self.sample()), sdk: sdk, python: "/usr/bin/python3")
        #expect(result.failure == nil, "\(result.failure ?? "")")
        #expect(result.errors.isEmpty, "\(result.errors)")
        #expect(result.warnings.isEmpty, "\(result.warnings)")
    }
}

// MARK: - Catalog, store and editor

struct ControllerEditorTests {

    @Test func categoriesRoundTripForEveryAction() {
        let actions: [ControllerAction] = [
            .transport(.undo), .mpcPad(3), .qlinkAbsolute(7), .qlinkRelative(16), .trackMute(9),
            .trackVolume(2), .trackPan(2), .trackSolo(5), .trackRecArm(128), .control("Tap Tempo"),
        ]
        for action in actions {
            let again = ControllerAction.make(action.category, keeping: action)
            #expect(again == action, "\(action.key)")
        }
    }

    @Test func switchingCategoryClampsTheNumber() {
        #expect(ControllerAction.make(.mpcPad, keeping: .trackVolume(100)) == .mpcPad(16))
        #expect(ControllerAction.make(.trackMute, keeping: .mpcPad(4)) == .trackMute(4))
        #expect(ControllerAction.make(.transport, keeping: .trackPan(1)) == .transport(.play))
        #expect(ControllerAction.mpcPad(1).settingNumber(99) == .mpcPad(16))
    }

    @Test func everyCategoryProducesAnInRangeAction() {
        for category in ActionCategory.allCases {
            #expect(ControllerAction.make(category).isInRange, "\(category)")
        }
        for category in LEDCategory.allCases {
            #expect(LEDState.make(category).isInRange, "\(category)")
            #expect(LEDState.make(category).category == category)
        }
    }

    @Test func portNameListKeepsTypedTextExactly() {
        var port = ControllerPort(names: [""])
        port.nameList = "My Controller,My Controller MIDI 1"
        #expect(port.names == ["My Controller", "My Controller MIDI 1"])
        port.nameList = "My "
        #expect(port.nameList == "My ")          // a typed space must survive
        port.nameList = "a,"
        #expect(port.nameList == "a,")
    }

    @MainActor @Test func settingCategoryMovesMessageTypeWhenItDoesNotFit() {
        let editor = ControllerEditor()
        editor.addBinding()
        let id = editor.project.bindings[0].id
        #expect(editor.project.bindings[0].trigger.kind == .note)
        editor.setCategory(.trackVolume, for: id)            // volume needs a CC
        #expect(editor.project.bindings[0].trigger.kind == .cc)
        #expect(editor.project.bindings[0].action == .trackVolume(1))
    }

    @MainActor @Test func deviceNameDrivesScriptNameUntilItIsEditedByHand() {
        let editor = ControllerEditor()
        editor.setDevice("Xone:K3")
        #expect(editor.project.scriptName == "xoneK3")
        editor.project.scriptName = "myScript"
        editor.setDevice("Xone:K2")
        #expect(editor.project.scriptName == "myScript")
    }

    @MainActor @Test func editingMarksDirtyAndDropsTheCheck() {
        let editor = ControllerEditor()
        editor.newProject()
        editor.project.manufacturer = "X"
        #expect(editor.isDirty)
    }

    // MARK: Store

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("controller-store-\(UUID().uuidString.prefix(8))")
    }

    @Test func saveWritesProjectAndScriptAndLoadsBack() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = ControllerStore(root: root)
        let project = ControllerGeneratorTests.sample()
        let result = try store.save(project)
        #expect(result.wroteScript)
        #expect(result.folder.lastPathComponent == "myController")
        for name in ["controller.json", "myController.ini", "myController.lua"] {
            #expect(FileManager.default.fileExists(atPath: result.folder.appendingPathComponent(name).path), "\(name)")
        }
        #expect(try store.load(result.folder) == project)
        #expect(store.list().map(\.lastPathComponent) == ["myController"])
    }

    @Test func projectWithErrorsKeepsTheOldScript() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = ControllerStore(root: root)
        var project = ControllerGeneratorTests.sample()
        let good = try store.save(project)
        let iniBefore = try String(contentsOf: good.folder.appendingPathComponent("myController.ini"), encoding: .utf8)
        project.outputs = []; project.leds[0].outputIndex = 0       // LED without an output port: error
        let result = try store.save(project)
        #expect(!result.wroteScript)
        #expect(try String(contentsOf: good.folder.appendingPathComponent("myController.ini"), encoding: .utf8) == iniBefore)
    }

    @Test func invalidScriptNameIsRefusedBeforeAnythingIsWritten() {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        var project = ControllerProject()
        project.scriptName = "../evil"
        #expect(throws: (any Error).self) { try ControllerStore(root: root).save(project) }
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test func installCopiesIntoADeviceFolderAndLeavesOthersAlone() throws {
        let devices = temporaryRoot(); defer { try? FileManager.default.removeItem(at: devices) }
        let other = devices.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try "keep".write(to: other.appendingPathComponent("other.ini"), atomically: true, encoding: .utf8)

        let folder = try ControllerStore.install(ControllerGenerator.generate(ControllerGeneratorTests.sample()), into: devices)
        #expect(folder.lastPathComponent == "myController")
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("myController.lua").path))
        #expect(try String(contentsOf: other.appendingPathComponent("other.ini"), encoding: .utf8) == "keep")
    }

    @Test func defaultRootSitsBesideThePluginProjects() {
        let root = ControllerStore.defaultRoot(projects: URL(fileURLWithPath: "/a/b/mpc-plugins"))
        #expect(root.path == "/a/b/mpc-controllers")
    }
}

// MARK: - Everything the editor can offer passes the SDK checker

struct ControllerFullCoverageTests {

    /// One row for every transport function, action category and light state.
    static func everything() -> ControllerProject {
        var p = ControllerProject()
        p.device = "Everything"; p.manufacturer = "Tests"; p.scriptName = "everything"
        p.endlessMagnitude = 2.5; p.qlinkFineAdjust = true
        p.inputs = [ControllerPort("Everything", "Everything MIDI 1")]
        p.outputs = [ControllerPort("Everything", "Everything MIDI 1"), ControllerPort("Everything 2")]
        var note = 0, cc = 0
        func trigger(_ action: ControllerAction) -> MIDITrigger {
            if action.allowedKinds.contains(.note) { note += 1; return MIDITrigger(kind: .note, number: note) }
            cc += 1; return MIDITrigger(kind: .cc, number: cc)
        }
        func add(_ action: ControllerAction) {
            p.bindings.append(ControlBinding(label: action.title, trigger: trigger(action), action: action))
        }
        ControllerAction.Transport.allCases.forEach { add(.transport($0)) }
        for category in ActionCategory.allCases where category != .transport && category != .namedButton {
            add(ControllerAction.make(category))
        }
        // CC-driven variants of buttons.
        for category in [ActionCategory.trackSolo, .trackRecArm] {
            cc += 1
            p.bindings.append(ControlBinding(label: "CC \(category.rawValue)", trigger: MIDITrigger(kind: .cc, number: 100 + cc),
                                             action: ControllerAction.make(category)))
        }
        add(.control("Tap Tempo"))
        cc += 1
        p.bindings.append(ControlBinding(label: "Mute button", trigger: MIDITrigger(kind: .cc, number: 120 + cc), action: .control("Mute")))
        for (i, category) in LEDCategory.allCases.enumerated() {
            p.leds.append(LEDRule(label: category.title, state: LEDState.make(category, track: i + 1),
                                  light: MIDITrigger(kind: i.isMultiple(of: 2) ? .note : .cc, number: 10 + i),
                                  outputIndex: i % 2, onValue: 100, offValue: 5))
        }
        return p
    }

    @Test func everyOfferedThingGeneratesWithoutIssues() {
        let out = ControllerGenerator.generate(Self.everything())
        #expect(out.issues.isEmpty, "\(out.issues.map(\.message))")
    }

    @Test func everyOfferedThingPassesTheSDKChecker() async throws {
        let sdk = URL(fileURLWithPath: NSHomeDirectory() + "/Development/sdks/mpc-sdk")
        try #require(FileManager.default.fileExists(atPath: ControllerChecker.scriptURL(sdk: sdk).path), "MPC SDK not installed here")
        let result = await ControllerChecker.check(ControllerGenerator.generate(Self.everything()), sdk: sdk, python: "/usr/bin/python3")
        #expect(result.failure == nil, "\(result.failure ?? "")")
        #expect(result.errors.isEmpty, "\(result.errors)")
        #expect(result.warnings.isEmpty, "\(result.warnings)")
    }
}

// MARK: - MIDI input, learn and encoders

struct MIDIInputTests {

    @Test func decodesChannelVoiceWords() {
        // Universal packet: type 2, group 0, status, data1, data2.
        #expect(MIDIMessage.parse(word: 0x2099_2464) == MIDIMessage(kind: .noteOn, channel: 10, number: 36, value: 100))
        #expect(MIDIMessage.parse(word: 0x2080_3C40) == MIDIMessage(kind: .noteOff, channel: 1, number: 60, value: 64))
        #expect(MIDIMessage.parse(word: 0x20B0_1445) == MIDIMessage(kind: .cc, channel: 1, number: 20, value: 69))
        #expect(MIDIMessage.parse(word: 0x20E3_0040)?.kind == .pitchBend)
        #expect(MIDIMessage.parse(word: 0x4000_0000) == nil)                 // not MIDI 1.0 channel voice
    }

    @Test func noteOnWithVelocityZeroIsANoteOff() {
        #expect(MIDIMessage.parse(word: 0x2090_3C00)?.kind == .noteOff)
    }

    @Test func wordsRoundTrip() {
        let note = MIDIMessage.word(kind: .note, channel: 10, number: 36, value: 100)
        #expect(MIDIMessage.parse(word: note) == MIDIMessage(kind: .noteOn, channel: 10, number: 36, value: 100))
        let cc = MIDIMessage.word(kind: .cc, channel: 16, number: 127, value: 5)
        #expect(MIDIMessage.parse(word: cc) == MIDIMessage(kind: .cc, channel: 16, number: 127, value: 5))
        // Out-of-range values are clamped, never wrapped into another message.
        #expect(MIDIMessage.parse(word: MIDIMessage.word(kind: .cc, channel: 99, number: 500, value: -4))
                == MIDIMessage(kind: .cc, channel: 16, number: 127, value: 0))
    }

    @Test func triggersExistOnlyForNotesAndCCs() {
        #expect(MIDIMessage(kind: .noteOn, channel: 2, number: 5, value: 1).trigger == MIDITrigger(kind: .note, channel: 2, number: 5))
        #expect(MIDIMessage(kind: .cc, channel: 2, number: 5, value: 1).trigger == MIDITrigger(kind: .cc, channel: 2, number: 5))
        #expect(MIDIMessage(kind: .pitchBend, channel: 1, number: 0, value: 1).trigger == nil)
    }

    // MARK: Encoder guess

    @Test func guessesKnobsAndEncoders() {
        #expect(EncoderGuess.guess([0, 12, 30, 55, 80, 101, 127]) == .absolute)
        #expect(EncoderGuess.guess([1, 1, 1, 1, 2, 1]) == .endlessTwosComplement)
        #expect(EncoderGuess.guess([127, 127, 126, 127]) == .endlessTwosComplement)
        #expect(EncoderGuess.guess([1, 1, 127, 1, 127]) == .endlessTwosComplement)
        #expect(EncoderGuess.guess([65, 65, 63, 65]) == .endlessOffset)
        #expect(EncoderGuess.guess([5]) == .undetermined)
        #expect(EncoderGuess.guess([64, 64, 64]) == .undetermined)
        // A knob swept slowly from the bottom starts 1, 2, 3…: not an encoder.
        #expect(EncoderGuess.guess([1, 2, 3, 4]) == .undetermined)
    }

    // MARK: Learn

    @MainActor private func editorWithControl(_ action: ControllerAction) -> (ControllerEditor, UUID) {
        let editor = ControllerEditor()
        editor.learnWindow = .milliseconds(20)
        editor.newProject()
        editor.addBinding()
        let id = editor.project.bindings[0].id
        editor.project.bindings[0].action = action
        return (editor, id)
    }

    @MainActor @Test func learningANoteFillsTheRowAtOnce() {
        let (editor, id) = editorWithControl(.transport(.play))
        editor.startLearning(.control(id))
        editor.receive(MIDIMessage(kind: .noteOn, channel: 10, number: 36, value: 100))
        #expect(editor.project.bindings[0].trigger == MIDITrigger(kind: .note, channel: 10, number: 36))
        #expect(editor.learning == nil)
        #expect(editor.learnNote?.contains("Note 36") == true)
    }

    @MainActor @Test func nothingHappensWhenNotLearning() {
        let (editor, _) = editorWithControl(.transport(.play))
        let before = editor.project
        editor.receive(MIDIMessage(kind: .noteOn, channel: 3, number: 99, value: 1))
        #expect(editor.project == before)
    }

    @MainActor @Test func learningAKnobKeepsAQLinkAbsolute() async throws {
        let (editor, id) = editorWithControl(.qlinkAbsolute(3))
        editor.startLearning(.control(id))
        for v in [0, 14, 33, 60, 90, 127] { editor.receive(MIDIMessage(kind: .cc, channel: 1, number: 20, value: v)) }
        for _ in 0..<200 where editor.learning != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(editor.project.bindings[0].trigger == MIDITrigger(kind: .cc, channel: 1, number: 20))
        #expect(editor.project.bindings[0].action == .qlinkAbsolute(3))
        #expect(editor.learning == nil)
    }

    @MainActor @Test func learningAnEncoderSwitchesTheQLinkToEndless() async throws {
        let (editor, id) = editorWithControl(.qlinkAbsolute(3))
        editor.startLearning(.control(id))
        for v in [1, 1, 1, 2, 1] { editor.receive(MIDIMessage(kind: .cc, channel: 1, number: 21, value: v)) }
        for _ in 0..<200 where editor.learning != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(editor.project.bindings[0].action == .qlinkRelative(3))     // number kept
        #expect(editor.learnNote?.contains("endless") == true)
    }

    @MainActor @Test func aKnobLearnedForAnEndlessQLinkSwitchesToAbsolute() async throws {
        let (editor, id) = editorWithControl(.qlinkRelative(2))
        editor.startLearning(.control(id))
        for v in [3, 20, 50, 90, 120] { editor.receive(MIDIMessage(kind: .cc, channel: 1, number: 22, value: v)) }
        for _ in 0..<200 where editor.learning != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(editor.project.bindings[0].action == .qlinkAbsolute(2))
    }

    @MainActor @Test func otherControlsDuringACCLearnAreIgnored() async throws {
        let (editor, id) = editorWithControl(.trackVolume(1))
        editor.startLearning(.control(id))
        editor.receive(MIDIMessage(kind: .cc, channel: 1, number: 48, value: 10))
        editor.receive(MIDIMessage(kind: .cc, channel: 1, number: 49, value: 99))     // another fader touched
        editor.receive(MIDIMessage(kind: .noteOn, channel: 1, number: 5, value: 99))
        for _ in 0..<200 where editor.learning != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(editor.project.bindings[0].trigger == MIDITrigger(kind: .cc, channel: 1, number: 48))
    }

    @MainActor @Test func pitchBendIsExplainedNotLearned() {
        let (editor, id) = editorWithControl(.transport(.play))
        let before = editor.project.bindings[0].trigger
        editor.startLearning(.control(id))
        editor.receive(MIDIMessage(kind: .pitchBend, channel: 1, number: 0, value: 90))
        #expect(editor.project.bindings[0].trigger == before)
        #expect(editor.learning != nil)
        #expect(editor.learnNote?.contains("can't be mapped") == true)
    }

    @MainActor @Test func aLightCanLearnTheButtonsNumber() {
        let editor = ControllerEditor()
        editor.newProject(); editor.addLED()
        let id = editor.project.leds[0].id
        editor.startLearning(.light(id))
        editor.receive(MIDIMessage(kind: .noteOn, channel: 2, number: 91, value: 127))
        #expect(editor.project.leds[0].light == MIDITrigger(kind: .note, channel: 2, number: 91))
    }

    @MainActor @Test func stoppingCancelsTheLearn() {
        let (editor, id) = editorWithControl(.transport(.play))
        let before = editor.project.bindings[0].trigger
        editor.startLearning(.control(id))
        editor.stopLearning()
        editor.receive(MIDIMessage(kind: .noteOn, channel: 7, number: 99, value: 1))
        #expect(editor.project.bindings[0].trigger == before)
        #expect(editor.learning == nil)
    }

    // MARK: Ports

    @Test func candidateNamesAreUniqueAndCommaFree() {
        let port = MIDIPortInfo(id: 1, ref: 0, endpointName: "Xone:K3", displayName: "Xone:K3", entityName: "Xone:K3",
                                deviceName: "XONE:K3 MIDI, 1", online: true)
        #expect(port.candidateNames == ["Xone:K3"])
        let multi = MIDIPortInfo(id: 2, ref: 0, endpointName: "Port 1", displayName: "My Pad Port 1", entityName: "", deviceName: "My Pad", online: true)
        #expect(multi.candidateNames == ["Port 1", "My Pad", "My Pad Port 1"])
    }

    @MainActor @Test func detectedPortsAreAddedOnceWithAllNames() {
        let editor = ControllerEditor()
        editor.newProject()
        let port = MIDIPortInfo(id: 2, ref: 0, endpointName: "Port 1", displayName: "My Pad Port 1", entityName: "", deviceName: "My Pad", online: true)
        editor.addDetected(port, input: true)
        editor.addDetected(port, input: true)
        editor.addDetected(port, input: false)
        #expect(editor.project.inputs.count == 1)
        #expect(editor.project.inputs[0].names == ["Port 1", "My Pad", "My Pad Port 1"])
        #expect(editor.project.outputs.count == 1)
    }

    // MARK: Endless encoder settings

    @Test func endlessSettingsAreWrittenOnlyWhenChangedAndUndone() {
        var p = ControllerGeneratorTests.sample()
        var lua = ControllerGenerator.generate(p).lua
        #expect(!lua.contains("SetInfiniteCCMagnitude"))             // defaults: nothing emitted
        p.endlessMagnitude = 2.5; p.qlinkFineAdjust = true
        lua = ControllerGenerator.generate(p).lua
        #expect(lua.contains("local endlessMagnitude = 2.5;"))
        #expect(lua.contains("SetInfiniteCCMagnitude(endlessMagnitude);"))
        #expect(lua.contains("SetQLinkFineAdjust(qlinkFineAdjust);"))
        #expect(lua.contains("SetInfiniteCCMagnitude(1.0);"))        // OnUnload restores the defaults
        #expect(lua.contains("SetQLinkFineAdjust(false);"))
    }

    @Test func endlessSettingsAreIgnoredWithoutAnEndlessQLink() {
        var p = ControllerGeneratorTests.sample()
        p.bindings.removeAll { if case .qlinkRelative = $0.action { true } else { false } }
        p.endlessMagnitude = 3
        #expect(!ControllerGenerator.generate(p).lua.contains("SetInfiniteCCMagnitude"))
    }

    @Test func absurdStepSizeIsAnError() {
        var p = ControllerGeneratorTests.sample()
        p.endlessMagnitude = 0
        #expect(ControllerGenerator.validate(p).contains { $0.severity == .error && $0.message.contains("step size") })
    }

    @Test func projectsSavedBeforeTheNewFieldsStillOpen() throws {
        let old = #"{"version":1,"device":"Old","manufacturer":"M","scriptName":"old","inputs":[],"outputs":[],"bindings":[],"leds":[]}"#
        let p = try JSONDecoder().decode(ControllerProject.self, from: Data(old.utf8))
        #expect(p.device == "Old" && p.endlessMagnitude == 1.0 && !p.qlinkFineAdjust)
    }

    @Test func qlinkOwnersListEveryControlPerQLink() {
        var p = ControllerProject()
        p.bindings = [
            ControlBinding(label: "Knob", trigger: .init(kind: .cc, number: 1), action: .qlinkAbsolute(1)),
            ControlBinding(label: "Encoder", trigger: .init(kind: .cc, number: 2), action: .qlinkRelative(1)),
            ControlBinding(label: "Button", trigger: .init(kind: .note, number: 3), action: .control("Q-Link 4")),
            ControlBinding(label: "Play", trigger: .init(kind: .note, number: 4), action: .transport(.play)),
        ]
        let owners = p.qlinkOwners
        #expect(owners[1]?.map(\.label) == ["Knob", "Encoder"])
        #expect(owners[4]?.map(\.label) == ["Button"])
        #expect(owners[2] == nil)
    }
}


// MARK: - Map screen: slots, controller choice, button groups

struct ControllerMapTests {

    @Test func everyNamedButtonIsInExactlyOneGroup() {
        let grouped = ControllerAction.buttonGroups.flatMap(\.names)
        #expect(grouped.count == Set(grouped).count, "a name is in two groups")
        #expect(Set(grouped) == Set(ControllerAction.controlNames), "missing: \(Set(ControllerAction.controlNames).subtracting(grouped)), unknown: \(Set(grouped).subtracting(ControllerAction.controlNames))")
    }

    @Test func qlinkKnobAndEndlessShareASlot() {
        #expect(ControllerAction.qlinkRelative(4).slot == ControllerAction.qlinkAbsolute(4).slot)
        #expect(ControllerAction.qlinkAbsolute(4).slot != ControllerAction.qlinkAbsolute(5).slot)
        #expect(ControllerAction.mpcPad(1).slot == .mpcPad(1))
    }

    @MainActor private func editor() -> ControllerEditor {
        let e = ControllerEditor()
        e.learnWindow = .milliseconds(20)
        e.newProject()
        return e
    }

    @MainActor @Test func learningASlotCreatesTheRowOnlyWhenSomethingArrives() {
        let e = editor()
        e.startLearning(.slot(.qlinkAbsolute(7)))
        #expect(e.project.bindings.isEmpty)               // nothing yet
        e.stopLearning()
        #expect(e.project.bindings.isEmpty)               // cancelled: no empty row left behind
        e.startLearning(.slot(.transport(.stop)))
        e.receive(MIDIMessage(kind: .noteOn, channel: 1, number: 92, value: 100))
        #expect(e.project.bindings.count == 1)
        #expect(e.project.bindings[0].action == .transport(.stop))
        #expect(e.project.bindings[0].trigger == MIDITrigger(kind: .note, channel: 1, number: 92))
    }

    @MainActor @Test func learningAgainUpdatesTheSameRow() {
        let e = editor()
        for number in [10, 11] {
            e.startLearning(.slot(.mpcPad(1)))
            e.receive(MIDIMessage(kind: .noteOn, channel: 10, number: number, value: 90))
        }
        #expect(e.project.bindings.count == 1)
        #expect(e.project.bindings[0].trigger.number == 11)
    }

    @MainActor @Test func aQLinkSlotLearnedFromAnEncoderBecomesEndlessAndKeepsItsNumber() async throws {
        let e = editor()
        e.startLearning(.slot(.qlinkAbsolute(9)))
        for v in [1, 1, 127, 1, 1] { e.receive(MIDIMessage(kind: .cc, channel: 1, number: 30, value: v)) }
        #expect(e.isLearning(.qlinkAbsolute(9)))          // still listening while the CC is sampled
        // Wait for the sampling window to end (up to 2 s) instead of a fixed sleep, which is flaky under load.
        for _ in 0..<200 where e.isLearning(.qlinkAbsolute(9)) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(e.project.bindings.count == 1)
        #expect(e.project.bindings[0].action == .qlinkRelative(9))
        #expect(e.binding(for: .qlinkAbsolute(9))?.id == e.project.bindings[0].id)   // found through the shared slot
        #expect(!e.isLearning(.qlinkAbsolute(9)))
    }

    @MainActor @Test func learningAUsedMessageTellsYou() {
        let e = editor()
        e.startLearning(.slot(.transport(.play)))
        e.receive(MIDIMessage(kind: .noteOn, channel: 1, number: 5, value: 90))
        e.startLearning(.slot(.transport(.stop)))
        e.receive(MIDIMessage(kind: .noteOn, channel: 1, number: 5, value: 90))
        #expect(e.learnNote?.contains("already used") == true)
        #expect(e.issues.contains { $0.severity == .error })
    }

    @MainActor @Test func unmapAndManualMapping() {
        let e = editor()
        e.mapManually(.mpcPad(3))
        e.mapManually(.mpcPad(3))                          // twice: still one row
        #expect(e.project.bindings.count == 1)
        e.mapManually(.mpcPad(4))
        #expect(e.project.bindings[0].trigger.number != e.project.bindings[1].trigger.number)   // no instant clash
        e.mapManually(.qlinkAbsolute(1))
        #expect(e.project.bindings.last?.trigger.kind == .cc)                                  // a Q-Link knob needs a CC
        e.unmap(.mpcPad(3))
        #expect(e.binding(for: .mpcPad(3)) == nil && e.binding(for: .mpcPad(4)) != nil)
    }

    @MainActor @Test func choosingAControllerFillsNameScriptAndPorts() {
        let e = editor()
        e.defaultManufacturer = "Dax"
        e.project.manufacturer = ""
        e.midi.sources = [
            MIDIPortInfo(id: 1, ref: 0, endpointName: "Xone:K3", displayName: "Xone:K3", entityName: "Xone:K3", deviceName: "Xone:K3", online: true),
            MIDIPortInfo(id: 3, ref: 0, endpointName: "Other", displayName: "Other", entityName: "Other", deviceName: "Other", online: true),
        ]
        e.midi.destinations = [
            MIDIPortInfo(id: 2, ref: 0, endpointName: "Xone:K3", displayName: "Xone:K3", entityName: "Xone:K3", deviceName: "Xone:K3", online: true),
        ]
        #expect(e.midi.devices == ["Other", "Xone:K3"])
        e.selectController("Xone:K3")
        #expect(e.project.device == "Xone:K3")
        #expect(e.project.scriptName == "xoneK3")
        #expect(e.project.manufacturer == "Dax")
        #expect(e.project.inputs.map(\.names) == [["Xone:K3"]])
        #expect(e.project.outputs.count == 1)
        #expect(e.midi.isConnected)
        #expect(e.midi.destinationID == 2)                 // tests go to this controller only
    }

    @MainActor @Test func aSavedProjectFindsItsControllerWithoutChangingTheProject() {
        let e = editor()
        e.project.device = "Xone:K3"
        e.project.inputs = [ControllerPort("Custom name")]
        let before = e.project
        e.midi.sources = [MIDIPortInfo(id: 1, ref: 0, endpointName: "Xone:K3", displayName: "Xone:K3", entityName: "", deviceName: "Xone:K3", online: true)]
        e.syncSelectionWithProject()
        #expect(e.midi.selectedDevice == "Xone:K3")
        #expect(e.project == before)
    }

    @MainActor @Test func aDisconnectedControllerReportsNotConnected() {
        let e = editor()
        e.midi.sources = []
        e.midi.selectDevice("Xone:K3")
        #expect(!e.midi.isConnected)
    }
}


// MARK: - Controllers with several ports

struct MultiPortControllerTests {

    /// A Launch Control XL 3 style controller: a DAW port and a MIDI port, each with an input and an output.
    @MainActor private func editorWithTwoPorts() -> ControllerEditor {
        let e = ControllerEditor()
        e.newProject()
        func port(_ id: Int32, _ endpoint: String, _ entity: String, _ entityID: Int32) -> MIDIPortInfo {
            MIDIPortInfo(id: id, ref: 0, endpointName: endpoint, displayName: "LCXL3 1 \(endpoint)", entityName: entity,
                         deviceName: "LCXL3 1", online: true, entityID: entityID)
        }
        e.midi.sources = [port(1, "LCXL3 1 DAW Out", "LCXL3 1 DAW", 10), port(2, "LCXL3 1 MIDI Out", "LCXL3 1 MIDI", 11)]
        e.midi.destinations = [port(3, "LCXL3 1 DAW In", "LCXL3 1 DAW", 10), port(4, "LCXL3 1 MIDI In", "LCXL3 1 MIDI", 11)]
        return e
    }

    @MainActor @Test func inAndOutOfOneEntityFormOnePort() {
        let ports = editorWithTwoPorts().midi.controllerPorts(of: "LCXL3 1")
        #expect(ports.map(\.title) == ["LCXL3 1 DAW", "LCXL3 1 MIDI"])
        #expect(ports[0].input?.id == 1 && ports[0].output?.id == 3)
        // Both directions' names are listed, like the official scripts do.
        #expect(ports[0].names.contains("LCXL3 1 DAW In"))
        #expect(ports[0].names.contains("LCXL3 1 DAW Out"))
        #expect(ports[0].names.contains("LCXL3 1 DAW"))
        #expect(Set(ports[0].names).count == ports[0].names.count)
    }

    @MainActor @Test func choosingTheControllerListsEveryPortInBothDirections() {
        let e = editorWithTwoPorts()
        e.selectController("LCXL3 1")
        #expect(e.project.inputs.count == 2 && e.project.outputs.count == 2)
        #expect(e.project.inputs[0].names == e.project.outputs[0].names)   // same port, same order: same index
    }

    @MainActor @Test func aPortCanBeSwitchedOffAndOnWithoutLosingTheOthers() {
        let e = editorWithTwoPorts()
        e.selectController("LCXL3 1")
        let ports = e.midi.controllerPorts(of: "LCXL3 1")
        let midiPort = ports[1], dawPort = ports[0]

        e.setPort(midiPort, used: false)
        #expect(e.project.inputs.count == 1 && e.project.outputs.count == 1)
        #expect(e.usesPort(dawPort) && !e.usesPort(midiPort))

        // A Windows name added to the DAW line survives switching the other port back on.
        e.project.inputs[0].names.append("MIDIIN2 (LCXL3 1 MIDI)")
        e.project.outputs[0].names.append("MIDIOUT2 (LCXL3 1 MIDI)")
        e.setPort(midiPort, used: true)
        #expect(e.project.inputs.count == 2)
        #expect(e.project.inputs[0].names.contains("MIDIIN2 (LCXL3 1 MIDI)"))
        #expect(e.project.outputs[0].names.contains("MIDIOUT2 (LCXL3 1 MIDI)"))
        #expect(e.project.inputs[0].names.first == dawPort.names.first)     // order kept: DAW is still index 0
    }

    @MainActor @Test func manuallyAddedLinesAreLeftAloneWhenTogglingPorts() {
        let e = editorWithTwoPorts()
        e.selectController("LCXL3 1")
        e.project.inputs.append(ControllerPort("Some other port"))
        e.setPort(e.midi.controllerPorts(of: "LCXL3 1")[1], used: false)
        #expect(e.project.inputs.contains { $0.names == ["Some other port"] })
    }

    @MainActor @Test func theGeneratedIniMatchesTheShapeOfAnOfficialMultiNameLine() {
        let e = editorWithTwoPorts()
        e.selectController("LCXL3 1")
        e.setPort(e.midi.controllerPorts(of: "LCXL3 1")[1], used: false)          // use the DAW port only
        e.project.inputs[0].names.append("MIDIIN2 (LCXL3 1 MIDI)")
        e.project.outputs[0].names.append("MIDIOUT2 (LCXL3 1 MIDI)")
        let lines = ControllerGenerator.generate(e.project).ini.split(separator: "\n").map(String.init)
        let input = lines.filter { $0.hasPrefix("input=") }, output = lines.filter { $0.hasPrefix("output=") }
        #expect(input.count == 1 && output.count == 1)
        #expect(input[0].contains("LCXL3 1 DAW In,") && input[0].hasSuffix(",MIDIIN2 (LCXL3 1 MIDI)"))
        #expect(output[0].hasSuffix(",MIDIOUT2 (LCXL3 1 MIDI)"))
        #expect(!input[0].contains(", "))                                           // no spaces around commas
    }

    @MainActor @Test func aLightPointsAtTheOutputLineByIndex() {
        let e = editorWithTwoPorts()
        e.selectController("LCXL3 1")
        e.addLED()
        e.project.leds[0].outputIndex = 1
        let lua = ControllerGenerator.generate(e.project).lua
        #expect(lua.contains("local outPort2 = 1;"))
        #expect(!ControllerGenerator.validate(e.project).contains { $0.message.contains("output port") })
    }
}
