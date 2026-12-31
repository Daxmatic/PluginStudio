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

    /// Runs the real remote half locally: the new folder replaces the old one whole, so leftovers go.
    @Test func deployingReplacesTheInstalledFolderWhole() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "deploy-replace-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let source = root.appending(path: "build"), drive = root.appending(path: "VST2 Plugins")
        try fm.createDirectory(at: source.appending(path: "Demo/VST"), withIntermediateDirectories: true)
        try fm.createDirectory(at: drive.appending(path: "Demo/VST"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: source.appending(path: "Demo/plugin.json"))
        try Data("new".utf8).write(to: source.appending(path: "Demo/VST/demo-arm64.so"))
        try Data("old".utf8).write(to: drive.appending(path: "Demo/VST/demo-arm32.so"))
        try Data("old".utf8).write(to: drive.appending(path: "Demo/VST/demo-arm64.so"))
        try Data("keep".utf8).write(to: drive.appending(path: "Other.txt"))

        let args = SSHDeploy.arguments(parent: source.path, name: "Demo", login: "x", folder: drive.path)
        let tar = Process(), shell = Process()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-C", source.path, "-cf", "-", "Demo"]
        tar.environment = ["COPYFILE_DISABLE": "1"]
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", try #require(args.last)]
        let pipe = Pipe()
        tar.standardOutput = pipe
        shell.standardInput = pipe
        try tar.run(); try shell.run()
        tar.waitUntilExit(); shell.waitUntilExit()
        #expect(shell.terminationStatus == 0)
        #expect(!fm.fileExists(atPath: drive.appending(path: "Demo/VST/demo-arm32.so").path))
        #expect(try String(contentsOf: drive.appending(path: "Demo/VST/demo-arm64.so"), encoding: .utf8) == "new")
        #expect(fm.fileExists(atPath: drive.appending(path: "Other.txt").path))
        #expect(!fm.fileExists(atPath: drive.appending(path: ".plugin-studio-stage").path))
    }

    @Test func buildingOneKindOfMPCRemovesTheOtherKindsOldLibrary() throws {
        let fm = FileManager.default
        let output = fm.temporaryDirectory.appending(path: "stale-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: output) }
        try fm.createDirectory(at: output.appending(path: "VST"), withIntermediateDirectories: true)
        try Data(#"{"name": "Demo", "file32": "VST/demo-arm32.so", "file64": "VST/demo-arm64.so"}"#.utf8)
            .write(to: output.appending(path: "plugin.json"))
        for file in ["VST/demo-arm32.so", "VST/demo-arm64.so"] { try Data("x".utf8).write(to: output.appending(path: file)) }
        #expect(StaleBuilds.removeMPCBuilds(otherThan: "file64", in: output) == ["VST/demo-arm32.so"])
        #expect(!fm.fileExists(atPath: output.appending(path: "VST/demo-arm32.so").path))
        #expect(fm.fileExists(atPath: output.appending(path: "VST/demo-arm64.so").path))
        let manifest = try JSONParser.parse(Data(contentsOf: output.appending(path: "plugin.json")))
        #expect(manifest["file32"] == nil && manifest["file64"]?.stringValue == "VST/demo-arm64.so")
    }

    @Test func theSSHLoginGivesTheInstallAddressAndUser() {
        #expect(SSHDeploy.host(of: "root@192.168.1.40") == "192.168.1.40")
        #expect(SSHDeploy.host(of: "mpc-live-iii.local") == "mpc-live-iii.local")
        #expect(SSHDeploy.host(of: "root@") == nil)
        #expect(SSHDeploy.user(of: "pi@mpc.local") == "pi")
        #expect(SSHDeploy.user(of: "mpc.local") == nil)
    }

    @Test func validatingAOneKindBuildOnlyForgivesTheUnbuiltKindsKey() {
        let only = ["OK     folder name", "ERROR  plugin.json is missing required keys: file32", "1 error, 2 warnings"]
        #expect(StaleBuilds.onlyUnbuiltKindMissing(in: only, unbuilt: "file32"))
        #expect(!StaleBuilds.onlyUnbuiltKindMissing(in: only, unbuilt: "file64"))
        #expect(!StaleBuilds.onlyUnbuiltKindMissing(in: only + ["ERROR  TUI.json: something else"], unbuilt: "file32"))
        // build.py's own validation: the copied plugin.json still lists the library that was not built.
        let fromBuild = ["OK     plugin.json: H90 by NULL (effect, uid NNMO)",
                         "ERROR  plugin.json \"file32\" = VST/h90-arm32.so does not exist in the plugin folder",
                         "1 error, 6 warnings",
                         "ERROR: validate.py reported problems with the output folder (see above)."]
        #expect(StaleBuilds.onlyUnbuiltKindMissing(in: fromBuild, unbuilt: "file32"))
        #expect(!StaleBuilds.onlyUnbuiltKindMissing(in: fromBuild, unbuilt: "file64"))
        #expect(!StaleBuilds.onlyUnbuiltKindMissing(in: ["ERROR: validate.py reported problems"], unbuilt: "file32"))
    }
}
