import Foundation
import Testing
@testable import MPC_UI_Studio

struct AgentLogTests {
    private func temp() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appending(path: "log-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func aRunIsAppendedToTheProjectsLogWithAHeaderOnce() throws {
        let folder = try temp(); defer { try? FileManager.default.removeItem(at: folder) }
        let run1: [ChatItem] = [ChatItem(kind: .user, text: "Make a pad"),
                                ChatItem(kind: .tool(name: "Bash", status: .done), text: "build.py"),
                                ChatItem(kind: .assistant, text: "Built it.")]
        AgentLog.append(run1[...], to: folder)
        AgentLog.append([ChatItem(kind: .user, text: "Add a ROM page")][...], to: folder)
        let text = try String(contentsOf: folder.appending(path: AgentLog.fileName), encoding: .utf8)
        #expect(text.components(separatedBy: "# Agent log").count == 2)
        #expect(text.contains("Make a pad") && text.contains("`Bash`") && text.contains("Built it.") && text.contains("Add a ROM page"))
    }

    @Test func theLogGoesToThePluginFolderThatChangedDuringTheRun() throws {
        let projects = try temp(); defer { try? FileManager.default.removeItem(at: projects) }
        let old = projects.appending(path: "Old"), new = projects.appending(path: "New")
        for d in [old, new] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        try "{}".write(to: old.appending(path: "plugin.json"), atomically: true, encoding: .utf8)
        let start = Date()
        try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(-3600)], ofItemAtPath: old.appending(path: "plugin.json").path)
        try "{}".write(to: new.appending(path: "plugin.json"), atomically: true, encoding: .utf8)
        func same(_ a: URL?, _ b: URL) -> Bool { a?.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path }
        #expect(same(AgentLog.projectFolder(workingDirectory: projects, since: start), new))
        #expect(same(AgentLog.projectFolder(workingDirectory: new, since: start), new))
        #expect(AgentLog.projectFolder(workingDirectory: projects, since: start.addingTimeInterval(3600)) == nil)
    }
}
