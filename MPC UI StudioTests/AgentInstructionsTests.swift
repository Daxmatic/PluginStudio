import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct AgentInstructionsTests {

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-agents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func store(_ scratch: ScratchDefaults) -> AgentInstructions {
        AgentInstructions(defaults: scratch.defaults)
    }

    @Test func importingAFolderTakesItsAGENTSFile() throws {
        let dir = try folder()
        try "Use tabs.".write(to: dir.appending(path: "AGENTS.md"), atomically: true, encoding: .utf8)
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let s = store(scratch)
        #expect(s.add(dir))
        #expect(s.files.first?.name == "AGENTS.md")
        #expect(!s.add(dir), "the same file is not added twice")
        #expect(!s.add(try folder()), "a folder without AGENTS.md adds nothing")
    }

    @Test func tickBoxesAndMasterSwitchDecideWhatIsSent() throws {
        let dir = try folder()
        let a = dir.appending(path: "AGENTS.md"), b = dir.appending(path: "Other.md")
        try "ALPHA rule".write(to: a, atomically: true, encoding: .utf8)
        try "BETA rule".write(to: b, atomically: true, encoding: .utf8)
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let s = store(scratch)
        s.add(a); s.add(b)
        #expect(s.promptText().contains("ALPHA") && s.promptText().contains("BETA"))

        s.setEnabled(false, for: s.files[0])
        #expect(!s.promptText().contains("ALPHA") && s.promptText().contains("BETA"))

        s.enabled = false
        #expect(s.promptText().isEmpty)
        #expect(s.active.isEmpty)
    }

    @Test func promptSaysMandatoryRulesWinAndCapsLongFiles() throws {
        let dir = try folder()
        let big = dir.appending(path: "AGENTS.md")
        try String(repeating: "x", count: AgentInstructions.maxCharactersPerFile + 500).write(to: big, atomically: true, encoding: .utf8)
        let text = AgentInstructions.promptText(for: [big.path])
        #expect(text.contains("hard rules win"))
        #expect(text.contains("cut"))
        #expect(text.count < AgentInstructions.maxCharactersPerFile + 1000)
    }

    @Test func missingFilesAreSkippedAndTheListSurvivesARestart() throws {
        let dir = try folder()
        let f = dir.appending(path: "AGENTS.md")
        try "keep".write(to: f, atomically: true, encoding: .utf8)
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let defaults = scratch.defaults
        let first = AgentInstructions(defaults: defaults)
        first.add(f)
        first.setEnabled(false, for: first.files[0])
        first.enabled = false

        let second = AgentInstructions(defaults: defaults)
        #expect(second.files.count == 1 && second.files[0].enabled == false && second.enabled == false)

        try FileManager.default.removeItem(at: f)
        second.enabled = true
        second.setEnabled(true, for: second.files[0])
        #expect(second.active.isEmpty && second.promptText().isEmpty)
    }

    @Test func foundFilesAreOfferedOnceAndTheEngineBriefCarriesTheText() throws {
        let dir = try folder()
        try "Project rule".write(to: dir.appending(path: "AGENTS.md"), atomically: true, encoding: .utf8)
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let s = store(scratch)
        #expect(s.suggestions(in: [dir.path, dir.path, ""]).count == 1)
        s.add(dir)
        #expect(s.suggestions(in: [dir.path]).isEmpty)

        var tc = AgentToolchain(builderSDK: "/b", mpcSDK: "/m", python: "/p", zig: "/z", claude: "/c", projects: "/pr", environment: [:])
        #expect(!AgentBrief.systemPrompt(tc).contains("Project rule"))
        tc.extraInstructions = s.promptText()
        #expect(AgentBrief.systemPrompt(tc).contains("Project rule"))
        #expect(AnthropicAPIEngine.systemPrompt(tc).contains("Project rule"))
    }
}
