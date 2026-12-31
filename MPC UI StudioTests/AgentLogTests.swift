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

    @Test func aRunOnlyCountsAsChangingAPluginWhenItsDesignFilesChanged() throws {
        let projects = try temp(); defer { try? FileManager.default.removeItem(at: projects) }
        let plugin = projects.appending(path: "Pad")
        try FileManager.default.createDirectory(at: plugin.appending(path: "skins"), withIntermediateDirectories: true)
        for name in ["plugin.json", "ui.json", "skins/TUI.json"] {
            try "{}".write(to: plugin.appending(path: name), atomically: true, encoding: .utf8)
        }
        let start = Date()
        func age(_ name: String, by seconds: TimeInterval) throws {
            try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: plugin.appending(path: name).path)
        }
        for name in ["plugin.json", "ui.json", "skins/TUI.json"] { try age(name, by: -3600) }
        func same(_ a: URL?, _ b: URL) -> Bool { a?.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path }
        // A run that only talked leaves the plugin it works in alone.
        #expect(AgentLog.changedProject(workingDirectory: plugin, since: start) == nil)
        // The agent rewrote the skin: that plugin changed, whether the run started in it or in the projects folder.
        try age("skins/TUI.json", by: 5)
        #expect(same(AgentLog.changedProject(workingDirectory: plugin, since: start), plugin))
        #expect(same(AgentLog.changedProject(workingDirectory: projects, since: start), plugin))
    }
}
