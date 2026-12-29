import Testing
import Foundation
@testable import MPC_UI_Studio

struct PluginProjectTests {

    /// A project like the SDK leaves behind: plugin.json, ui.json and a built output with a generated skin.
    private func makeProject(built: Bool = true, uiJSON: Bool = true) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-proj-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: root.appending(path: "plugin.json"))
        if uiJSON { try Data("{}".utf8).write(to: root.appending(path: "ui.json")) }
        if built {
            let skins = root.appending(path: "build/Acme - VST - Demo/Plugin Skins")
            try fm.createDirectory(at: skins, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: skins.appending(path: "TUI.json"))
        }
        return root
    }

    @Test func pickingTheBuildOutputFindsTheProject() throws {
        let root = try makeProject()
        let output = root.appending(path: "build/Acme - VST - Demo")
        #expect(PluginProject.resolveRoot(output).standardizedFileURL == root.standardizedFileURL)
        #expect(PluginProject.resolveRoot(output.appending(path: "Plugin Skins")).standardizedFileURL == root.standardizedFileURL)
        #expect(PluginProject.resolveRoot(root) == root)
    }

    @Test func buildFolderWithoutPluginManifestStaysAsPicked() throws {
        let other = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-nobuild-\(UUID().uuidString)/build/X")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        #expect(PluginProject.resolveRoot(other) == other)
    }

    @Test func uiSourceFollowsTheFolders() throws {
        let root = try makeProject()
        let project = PluginProject(root: root)
        #expect(project.uiSource == .generated)
        try project.takeOverGeneratedSkin()
        #expect(project.uiSource == .handWritten)
        #expect(FileManager.default.fileExists(atPath: root.appending(path: "skins/TUI.json").path))
        let away = try project.returnToGeneratedUI()
        #expect(project.uiSource == .generated)
        #expect(FileManager.default.fileExists(atPath: away.appending(path: "TUI.json").path))
    }

    @Test func takeOverRefusesTwiceAndWithoutBuild() throws {
        let built = PluginProject(root: try makeProject())
        try built.takeOverGeneratedSkin()
        #expect(throws: PluginProject.ProjectError.self) { try built.takeOverGeneratedSkin() }
        let unbuilt = PluginProject(root: try makeProject(built: false))
        #expect(throws: PluginProject.ProjectError.self) { try unbuilt.takeOverGeneratedSkin() }
        #expect(unbuilt.uiSource == .generated)
    }

    @Test func emptyProjectHasNoUI() throws {
        let project = PluginProject(root: try makeProject(built: false, uiJSON: false))
        #expect(project.uiSource == .none)
    }

    // MARK: SSH deploy

    @Test func sshInputValidation() {
        #expect(SSHDeploy.validate(login: "root@192.168.1.20", folder: "/media/x") == nil)
        #expect(SSHDeploy.validate(login: "-oProxyCommand=x@h", folder: "/media/x") != nil)
        #expect(SSHDeploy.validate(login: "root@192.168.1.20", folder: "media/x") != nil)
        #expect(SSHDeploy.validate(login: "root@192.168.1.20", folder: "/") != nil)
        #expect(SSHDeploy.validate(login: "", folder: "/media/x") != nil)
    }

    @Test func sshQuotingAndArguments() {
        #expect(SSHDeploy.shellQuote("a'b") == "'a'\\''b'")
        let args = SSHDeploy.arguments(parent: "/tmp/p q", name: "Acme - VST - Demo", login: "root@10.0.0.2", folder: "/media/it's")
        #expect(args.first == "-c")
        #expect(args.contains("/tmp/p q"))
        #expect(args.contains("root@10.0.0.2"))
        #expect(args.last?.contains("'/media/it'\\''s'") == true)
    }

    @Test func sshDeployLeavesOutMacMetadataFiles() throws {
        let args = SSHDeploy.arguments(parent: "/tmp/p", name: "Demo", login: "root@10.0.0.2", folder: "/media/plugins")
        let script = try #require(args.dropFirst().first)
        #expect(script.contains("--exclude '.DS_Store'"))
        #expect(script.contains("--exclude '._*'"))
        // Leftovers from earlier installs are removed inside the plugin's own folder only.
        let remote = try #require(args.last)
        #expect(remote.contains(#"find '/media/plugins/Demo' \( -name .DS_Store -o -name '._*' \) -exec rm -f {} \;"#))
    }

    /// Runs the real local half: the tar stream must not contain Finder files, whatever the drive.
    @Test func theTarStreamHasNoFinderFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "deploy-\(UUID().uuidString)")
        let plugin = root.appending(path: "Demo")
        try fm.createDirectory(at: plugin.appending(path: "skins"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for file in ["plugin.so", ".DS_Store", "._.DS_Store", "skins/TUI.json", "skins/.DS_Store", "skins/._TUI.json"] {
            try Data("x".utf8).write(to: plugin.appending(path: file))
        }
        let tar = Process()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-C", root.path, "--exclude", ".DS_Store", "--exclude", "._*", "-cf", "-", "Demo"]
        tar.environment = ["COPYFILE_DISABLE": "1"]
        let list = Process()
        list.executableURL = URL(filePath: "/usr/bin/tar")
        list.arguments = ["-tf", "-"]
        let pipe = Pipe(), out = Pipe()
        tar.standardOutput = pipe
        list.standardInput = pipe
        list.standardOutput = out
        try tar.run(); try list.run()
        tar.waitUntilExit(); list.waitUntilExit()
        let names = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(names.contains("Demo/plugin.so"))
        #expect(names.contains("Demo/skins/TUI.json"))
        #expect(!names.contains("DS_Store"))
        #expect(!names.contains("._"))
    }
}
