import Foundation
import Testing
@testable import MPC_UI_Studio

struct AttachmentTests {

    private func brief(_ urls: [URL] = []) -> NewPluginBrief {
        var b = NewPluginBrief()
        b.manufacturer = "Acme"; b.name = "Pad"; b.description = "A pad"
        b.attach(urls)
        return b
    }

    @Test func noAttachmentsLeavesThePromptUnchanged() {
        #expect(!brief().prompt.contains("Reference material"))
    }

    @Test func attachmentsAreListedAsReadOnlyReferenceToRebuildFresh() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "attach-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let prompt = brief([dir]).prompt
        #expect(prompt.contains("Reference material"))
        #expect(prompt.contains(dir.standardizedFileURL.path + "/ (folder)"))
        #expect(prompt.contains("FRESH plugin"))
        #expect(prompt.contains("AGENTS.md"))
    }

    @Test func duplicatesAndFilesInsideAnAttachedFolderAreSkipped() {
        let folder = URL(fileURLWithPath: "/tmp/old-plugin")
        let file = folder.appending(path: "src/main.cpp")
        var b = brief([file, file])
        #expect(b.attachments.count == 1)
        b.attach([folder])               // the folder replaces the file it contains
        #expect(b.attachments == [folder.standardizedFileURL])
        b.attach([file])                 // already covered by the folder
        #expect(b.attachments.count == 1)
    }

    @Test func attachedPathsAreReadableButNeverWritable() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "attach-\(UUID().uuidString)")
        let old = root.appending(path: "old"), projects = root.appending(path: "projects")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let tc = AgentToolchain(builderSDK: "/b", mpcSDK: "/m", python: "/p", zig: "/z", claude: "/c",
                                projects: projects.path, environment: [:], referencePaths: [old.path])
        let tools = AgentTools(toolchain: tc, workingDirectory: projects)
        let target = old.appending(path: "main.cpp").path
        #expect(tools.resolve(target, within: tools.readRoots) != nil)
        #expect(tools.resolve(target, within: tools.writeRoots) == nil)
    }

    @Test func theCLIGetsAnAddDirPerAttachmentAndTheReadOnlyRule() {
        var tc = AgentToolchain(builderSDK: "/b", mpcSDK: "/m", python: "/p", zig: "/z", claude: "/c",
                                projects: "/pr", environment: [:], referencePaths: ["/old/plugin"])
        let args = AgentBrief.arguments(AgentRequest(prompt: "x", workingDirectory: URL(fileURLWithPath: "/tmp"),
                                                     resumeSessionID: nil, toolchain: tc))
        #expect(zip(args, args.dropFirst()).contains { $0 == "--add-dir" && $1 == "/old/plugin" })
        #expect(AgentBrief.systemPrompt(tc).contains("read-only"))
        tc.referencePaths = []
    }
}

struct ZigCacheTests {
    @Test func theZigCacheLivesInsideTheProjectsFolder() {
        #expect(ToolchainConfig.zigCacheFolder(projects: "/p/plugins") == "/p/plugins/.zig-cache")
        #expect(ToolchainConfig.zigCacheFolder(projects: " ") == nil)
    }
}
