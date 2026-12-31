//
//  BuildRunner.swift
//  MPC UI Studio
//
//  Runs the Plugin Builder SDK's own steps for a project — build, host_sim
//  test, UI previews, validation — and, only on an explicit request, installs
//  the result on an MPC the user picked.
//

import Foundation
import Observation

@Observable
final class BuildRunner {

    enum StepState: Equatable { case idle, running, passed, failed }

    struct Step: Identifiable {
        enum Kind: String { case build = "Build", params = "Parameters", test = "Test", preview = "Preview", validate = "Validate" }
        let kind: Kind
        var id: String { kind.rawValue }
        var state: StepState = .idle
        var log: [String] = []
        var symbol: String {
            switch kind {
            case .build: "hammer"
            case .params: "slider.horizontal.3"
            case .test: "waveform.badge.magnifyingglass"
            case .preview: "photo.on.rectangle"
            case .validate: "checkmark.shield"
            }
        }
        var detail: String {
            switch kind {
            case .build: "Compile with Zig for this computer and the MPCs chosen above"
            case .params: "Units, limits, defaults and choices of every parameter"
            case .test: "Run the plugin in the host simulator and render a WAV"
            case .preview: "Render PNG previews of every touch page"
            case .validate: "Check the folder, skins and parameters"
            }
        }
    }

    struct MPCDevice: Identifiable, Hashable {
        let id: String
        let name: String
        let address: String
    }

    /// Which standalone MPCs to build for. One of the two takes about half the time of both.
    enum MPCTarget: String, CaseIterable, Identifiable {
        case all, arm64, arm32
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "32-bit and 64-bit"
            case .arm64: "64-bit only"
            case .arm32: "32-bit only"
            }
        }
        var models: String {
            switch self {
            case .all: "Every standalone MPC"
            case .arm64: "MPC Live II, Live III, One+, Key 61, X SE"
            case .arm32: "MPC Live, X, One (the first models)"
            }
        }
    }

    /// Which computers the desktop build is for: all four, or only the kind this one is.
    enum DesktopPlatforms: String, CaseIterable, Identifiable {
        case all, this
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "macOS and Windows"
            case .this: "This Mac only"
            }
        }
    }

    var project: URL?
    var desktop = UserDefaults.standard.bool(forKey: "buildDesktop") {
        didSet { UserDefaults.standard.set(desktop, forKey: "buildDesktop") }
    }
    var mpcTarget = MPCTarget(rawValue: UserDefaults.standard.string(forKey: "buildMPCTarget") ?? "") ?? .all {
        didSet { UserDefaults.standard.set(mpcTarget.rawValue, forKey: "buildMPCTarget") }
    }
    var desktopPlatforms = DesktopPlatforms(rawValue: UserDefaults.standard.string(forKey: "buildDesktopPlatforms") ?? "") ?? .all {
        didSet { UserDefaults.standard.set(desktopPlatforms.rawValue, forKey: "buildDesktopPlatforms") }
    }
    private(set) var steps: [Step] = [.init(kind: .build), .init(kind: .params), .init(kind: .test), .init(kind: .preview), .init(kind: .validate)]
    private(set) var isRunning = false
    private(set) var previews: [URL] = []

    // Install
    private(set) var devices: [MPCDevice] = []
    private(set) var discoveryNote: String?
    private(set) var isDiscovering = false
    private(set) var installLog: [String] = []
    private(set) var isInstalling = false

    // Deploy over SSH (an alternative to mpc_remote.py)
    var sshLogin: String { didSet { UserDefaults.standard.set(sshLogin, forKey: "deploy.sshLogin") } }
    var sshFolder: String { didSet { UserDefaults.standard.set(sshFolder, forKey: "deploy.sshFolder") } }
    /// An MPC to install on by address, for when Find MPCs does not list it. Empty: the host of the SSH login.
    var installAddress: String = UserDefaults.standard.string(forKey: "install.address") ?? "" {
        didSet { UserDefaults.standard.set(installAddress, forKey: "install.address") }
    }

    /// The drive Install puts the plugin on: its name, mount point or number as the SDK installer lists them
    /// (Drives…). Empty: the installer's choice, the internal storage.
    var installDrive: String = UserDefaults.standard.string(forKey: "install.drive") ?? "" {
        didSet { UserDefaults.standard.set(installDrive, forKey: "install.drive") }
    }

    /// The address typed for Install, else the host part of the SSH login ("root@192.168.1.40" → 192.168.1.40).
    var installTarget: String {
        let typed = installAddress.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { return typed }
        return SSHDeploy.host(of: sshLogin) ?? ""
    }
    private(set) var deployLog: [String] = []
    private(set) var isDeploying = false
    /// How the last deployment ended: nil before any (or while running), true when it succeeded.
    private(set) var deploySucceeded: Bool?

    @ObservationIgnored private var currentHandle: ProcessHandle?
    /// Runs just before the Build step, with the project folder; its lines open the step's log.
    /// The app cleans up skins/ here, so old pictures and set-aside skins don't reach the MPC.
    @ObservationIgnored var beforeBuild: ((URL) -> [String])?

    init() {
        let defaults = UserDefaults.standard
        sshLogin = defaults.string(forKey: "deploy.sshLogin") ?? "root@"
        sshFolder = defaults.string(forKey: "deploy.sshFolder") ?? ""
    }

    // MARK: Pipeline

    func runAll(_ tc: ToolchainConfig) async {
        guard let project, !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        for i in steps.indices { steps[i].state = .idle; steps[i].log = [] }
        for kind in [Step.Kind.build, .params, .test, .preview, .validate] {
            let ok = await run(kind, project: project, tc: tc)
            if !ok { break }
        }
    }

    func runStep(_ kind: Step.Kind, _ tc: ToolchainConfig) async {
        guard let project, !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        _ = await run(kind, project: project, tc: tc)
    }

    func cancel() { currentHandle?.terminate() }

    private func index(_ kind: Step.Kind) -> Int { steps.firstIndex(where: { $0.kind == kind }) ?? 0 }

    @discardableResult
    private func run(_ kind: Step.Kind, project: URL, tc: ToolchainConfig) async -> Bool {
        let i = index(kind)
        steps[i].state = .running
        steps[i].log = []
        if kind == .build, let lines = beforeBuild?(project) { steps[i].log += lines }
        if kind == .build { steps[i].log += await BrowserImages.make(project: project, style: nil, tc: tc, remake: false) }

        if kind == .params { return await runParameterCheck(project: project, tc: tc, step: i) }

        guard let command = command(for: kind, project: project, tc: tc) else {
            steps[i].log = ["Nothing to run for this step. Build the project first."]
            steps[i].state = .failed
            return false
        }
        steps[i].log.append("$ \(([command.executable] + command.arguments).joined(separator: " "))")

        let (stream, handle) = ProcessRunner.start(executable: command.executable, arguments: command.arguments,
                                                   directory: tc.builderSDKURL, environment: tc.childEnvironment)
        currentHandle = handle
        var status: Int32 = -1
        for await event in stream {
            switch event {
            case .stdout(let line), .stderr(let line):
                steps[i].log.append(line)
                if steps[i].log.count > 3000 { steps[i].log.removeFirst(500) }
            case .exit(let code): status = code
            }
        }
        currentHandle = nil
        // host_sim reports FAIL lines but may still exit 0; treat them as failures.
        let reportedFailure = kind == .test && steps[i].log.contains { $0.contains("FAIL") }
        var passed = status == 0 && !reportedFailure
        // build.py validates too, so a build for one kind of MPC "fails" on the other kind's plugin.json line alone.
        if kind == .validate || kind == .build, !passed, status != -1, !reportedFailure, mpcTarget != .all,
           StaleBuilds.onlyUnbuiltKindMissing(in: steps[i].log, unbuilt: mpcTarget == .arm64 ? "file32" : "file64") {
            passed = true
            steps[i].log.append("Plugin Studio: this build is for \(mpcTarget.title) MPCs, so plugin.json has no \(mpcTarget == .arm64 ? "file32" : "file64") on purpose. That is the only error: everything else validated. Build 32-bit and 64-bit for a plugin to share.")
        }
        steps[i].state = passed ? .passed : .failed
        if kind == .build, passed { fixMenuOverlays(in: project, step: i) }
        if kind == .build, passed, mpcTarget != .all, let output = outputFolder(in: project) {
            let kept = mpcTarget == .arm64 ? "file64" : "file32"
            for file in StaleBuilds.removeMPCBuilds(otherThan: kept, in: output) {
                steps[i].log.append("Plugin Studio: removed \(file) from an earlier build; it was not built this time and would not match this one.")
            }
        }
        if kind == .preview { loadPreviews(project) }
        return passed
    }

    /// Reading and parsing every source file of the plugin happens off the main actor.
    @concurrent
    private static func lintSource(of project: URL) async -> [ParamIssue] {
        ParamsChecker.lintProject(project)
    }

    /// Native parameter check: lints the C++ source, saves the plugin's exact parameter data
    /// (build/params.full.json via `host_sim describe`) and checks it.
    private func runParameterCheck(project: URL, tc: ToolchainConfig, step i: Int) async -> Bool {
        var issues = await Self.lintSource(of: project)
        steps[i].log.append("Checked parameter declarations in the source.")

        if let library = nativeLibrary(in: project) {
            let host = tc.builderSDKURL.appending(path: ".sdk-tools/host_sim").path
            let result = await ProcessRunner.run(executable: host, arguments: [library.path, "describe"],
                                                 directory: tc.builderSDKURL, environment: tc.childEnvironment)
            if result.ok, let json = try? JSONParser.parse(result.output) {
                let full = ParamsChecker.enrich(json)
                let target = project.appending(path: "build/params.full.json")
                do {
                    try Data(JSONWriter.string(full, trailingNewline: true).utf8).write(to: target, options: .atomic)
                    steps[i].log.append("Saved \(target.lastPathComponent) with exact types, units and limits.")
                } catch {
                    steps[i].log.append("Could not save params.full.json: \(error.localizedDescription)")
                }
                issues += ParamsChecker.checkData(full)
                steps[i].log.append("Checked \(json["params"]?.arrayValue?.count ?? 0) parameters.")
            } else {
                issues.append(ParamIssue(severity: .warning, message: "host_sim describe produced no parameter data.",
                                         fix: "check that the plugin builds and loads", location: nil))
            }
        } else {
            steps[i].log.append("No native library yet: only the source was checked. Build first for the full check.")
        }

        let failures = issues.filter { $0.severity == .error }
        steps[i].log += issues.sorted { $0.severity.rawValue < $1.severity.rawValue }.map(\.line)
        steps[i].log.append(failures.isEmpty ? "Parameters are fully declared." : "\(failures.count) parameter problem\(failures.count == 1 ? "" : "s") to fix.")
        steps[i].state = failures.isEmpty ? .passed : .failed
        return failures.isEmpty
    }

    private func command(for kind: Step.Kind, project: URL, tc: ToolchainConfig) -> (executable: String, arguments: [String])? {
        let python = tc.pythonPath
        switch kind {
        case .params:
            return nil
        case .build:
            var args = ["tools/build.py", "--toolchain", "zig", "--zig", tc.zigPath]
            args += Self.targetArguments(mpc: mpcTarget, desktop: desktop, platforms: desktopPlatforms)
            args.append(project.path)
            return (python, args)
        case .test:
            guard let library = nativeLibrary(in: project) else { return nil }
            let host = tc.builderSDKURL.appending(path: ".sdk-tools/host_sim").path
            return (host, [library.path, "test", "--wav", project.appending(path: "build/test.wav").path])
        case .preview:
            return (python, ["tools/preview_ui.py", project.path])
        case .validate:
            return (python, ["tools/validate.py", project.path])
        }
    }

    /// The SDK build tool's options for what to build. The native library is always built: the parameter dump,
    /// the test and the presets need it.
    nonisolated static func targetArguments(mpc: MPCTarget, desktop: Bool, platforms: DesktopPlatforms) -> [String] {
        var args: [String] = []
        if mpc != .all { args += ["--target", mpc.rawValue] }
        if desktop {
            args.append("--desktop")
            if platforms == .this { args += ["--desktop-platforms", "this"] }
        }
        return args
    }

    private func nativeLibrary(in project: URL) -> URL? {
        let dir = project.appending(path: "build/native")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.first { ["dylib", "so", "dll"].contains($0.pathExtension) }
    }

    func loadPreviews(_ project: URL) {
        let dir = project.appending(path: "build/preview")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        previews = files.filter { $0.pathExtension.lowercased() == "png" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// The SDK writes menu overlay actions with the handle "Data", which leaves the MPC's list without names.
    private func fixMenuOverlays(in project: URL, step i: Int) {
        guard let skins = outputFolder(in: project)?.appending(path: "Plugin Skins") else { return }
        for name in ["TUI.json"] {   // the touch screen; the desktop files are left as the SDK writes them
            let url = skins.appending(path: name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                let changed = try MenuOverlayHandles.fix(fileAt: url)
                if changed > 0 { steps[i].log.append("Plugin Studio: \(changed) menu action\(changed == 1 ? "" : "s") in \(name) now open the list with its names.") }
            } catch {
                steps[i].log.append("Plugin Studio: could not check the menu actions in \(name): \(error.localizedDescription)")
            }
        }
    }

    /// The finished "<Manufacturer> - VST - <Name>" output folder, if there is one.
    func outputFolder(in project: URL) -> URL? {
        let fm = FileManager.default
        let build = project.appending(path: "build")
        let items = (try? fm.contentsOfDirectory(at: build, includingPropertiesForKeys: nil)) ?? []
        return items.first { $0.lastPathComponent.contains(" - VST - ") }
    }

    // MARK: Install (explicit user action only)

    /// Read-only: lists MPCs on the network. No confirmation needed.
    func discover(_ tc: ToolchainConfig) async {
        isDiscovering = true
        defer { isDiscovering = false }
        devices = []
        discoveryNote = nil
        let result = await ProcessRunner.run(executable: tc.pythonPath, arguments: ["tools/mpc_discover.py", "--json"],
                                             directory: tc.builderSDKURL, environment: tc.childEnvironment)
        guard result.ok, let json = try? JSONParser.parse(result.output) else {
            discoveryNote = result.combined.isEmpty ? "No MPC found." : String(result.combined.suffix(300))
            return
        }
        let list = json.arrayValue ?? (json["devices"] ?? json["mpcs"])?.arrayValue ?? []
        for entry in list {
            let host = entry["host"]?.stringValue ?? entry["hostname"]?.stringValue ?? entry["address"]?.stringValue
                ?? entry["ip"]?.stringValue ?? ""
            let name = entry["name"]?.stringValue ?? entry["model"]?.stringValue ?? host
            guard !host.isEmpty else { continue }
            devices.append(MPCDevice(id: host, name: name, address: host))
        }
        if devices.isEmpty { discoveryNote = "No MPC found. Is it on the same network with External Plugin Support enabled?" }
    }

    /// Install the project on one MPC. The caller must have asked the user first.
    func install(on device: MPCDevice, _ tc: ToolchainConfig) async {
        guard let project, !isInstalling else { return }
        isInstalling = true
        defer { isInstalling = false }
        installLog = ["Installing on \(device.name)…"]
        let (stream, handle) = ProcessRunner.start(
            executable: tc.pythonPath,
            arguments: ["tools/mpc_remote.py", "--address", device.address] + userArguments + driveArguments
                + ["--yes", "add", project.path],
            directory: tc.builderSDKURL, environment: tc.childEnvironment)
        currentHandle = handle
        for await event in stream {
            switch event {
            case .stdout(let line), .stderr(let line): installLog.append(line)
            case .exit(let code): installLog.append(code == 0 ? "Done." : "Install failed (exit \(code)).")
            }
        }
        currentHandle = nil
    }

    /// List the MPC's drives with the SDK installer, in the install log, so one can be named for Install.
    func listDrives(on address: String, _ tc: ToolchainConfig) async {
        guard !isInstalling, !address.isEmpty else { return }
        isInstalling = true
        defer { isInstalling = false }
        installLog = ["Drives on \(address):"]
        let (stream, handle) = ProcessRunner.start(
            executable: tc.pythonPath,
            arguments: ["tools/mpc_remote.py", "--address", address] + userArguments + ["--no-color", "drives"],
            directory: tc.builderSDKURL, environment: tc.childEnvironment)
        currentHandle = handle
        for await event in stream {
            switch event {
            case .stdout(let line), .stderr(let line): installLog.append(line)
            case .exit(let code):
                installLog.append(code == 0 ? "Type a drive's name (or its number) in the Drive field to install there."
                                            : "Could not list the drives (exit \(code)).")
            }
        }
        currentHandle = nil
    }

    /// The chosen drive for mpc_remote.py; none lets it pick the internal storage.
    var driveArguments: [String] {
        let drive = installDrive.trimmingCharacters(in: .whitespaces)
        return drive.isEmpty ? [] : ["--drive", drive]
    }

    /// The SSH login's user for mpc_remote.py, when it is not its default (root).
    private var userArguments: [String] {
        guard let user = SSHDeploy.user(of: sshLogin), user != "root" else { return [] }
        return ["--user", user]
    }

    // MARK: Deploy over SSH (explicit user action only)

    /// Copy the finished plugin folder to `sshFolder` on the MPC over SSH. The caller must have asked the user first.
    /// Uses key or agent login only (it never waits for a password), and accepts a device's host key the first time it is seen.
    func deployViaSSH(_ tc: ToolchainConfig) async {
        guard let project, !isDeploying else { return }
        deploySucceeded = nil
        guard let output = outputFolder(in: project) else {
            deployLog = ["There is no build output yet. Build the plugin first."]
            deploySucceeded = false
            return
        }
        if let problem = SSHDeploy.validate(login: sshLogin, folder: sshFolder) {
            deployLog = [problem]
            deploySucceeded = false
            return
        }
        isDeploying = true
        defer { isDeploying = false }
        let login = sshLogin.trimmingCharacters(in: .whitespaces)
        let folder = sshFolder.trimmingCharacters(in: .whitespaces)
        deployLog = ["Copying \(output.lastPathComponent) to \(login):\(folder) …"]
        let (stream, handle) = ProcessRunner.start(
            executable: "/bin/sh",
            arguments: SSHDeploy.arguments(parent: output.deletingLastPathComponent().path, name: output.lastPathComponent,
                                           login: login, folder: folder),
            directory: output.deletingLastPathComponent(),
            environment: tc.childEnvironment.merging(["COPYFILE_DISABLE": "1"]) { $1 })
        currentHandle = handle
        var status: Int32 = -1
        for await event in stream {
            switch event {
            case .stdout(let line), .stderr(let line): deployLog.append(line)
            case .exit(let code): status = code
            }
        }
        currentHandle = nil
        deploySucceeded = status == 0
        deployLog.append(status == 0 ? "Done. The plugin is in \(folder)/\(output.lastPathComponent)."
                                     : "Deploy failed (exit \(status)). Check the address, the folder and that SSH key login works.")
    }
}

/// Building and checking the SSH deploy command. Pure, so it can be tested without a device.
nonisolated enum SSHDeploy {

    /// A readable problem with the inputs, or nil when they are fine.
    static func validate(login: String, folder: String) -> String? {
        let login = login.trimmingCharacters(in: .whitespaces)
        let folder = folder.trimmingCharacters(in: .whitespaces)
        let loginPattern = /^[A-Za-z0-9_][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9._:-]*$/
        guard login.wholeMatch(of: loginPattern) != nil else {
            return "Enter the login as user@address, for example root@192.168.1.20."
        }
        guard folder.hasPrefix("/"), folder.count > 1 else {
            return "Enter the deployment folder as a full path on the MPC, starting with /."
        }
        if folder.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return "The folder must not contain control characters or line breaks."
        }
        return nil
    }

    /// Make `text` safe as one word for a POSIX shell.
    /// "root@192.168.1.40" → "192.168.1.40"; nil when there is no host.
    static func host(of login: String) -> String? {
        let trimmed = login.trimmingCharacters(in: .whitespaces)
        let host = trimmed.split(separator: "@", maxSplits: 1).last.map(String.init) ?? ""
        return host.isEmpty || trimmed.hasSuffix("@") ? nil : host
    }

    /// "pi@mpc.local" → "pi"; nil without a user part.
    static func user(of login: String) -> String? {
        let parts = login.trimmingCharacters(in: .whitespaces).split(separator: "@", maxSplits: 1)
        return parts.count == 2 && !parts[0].isEmpty ? String(parts[0]) : nil
    }

    static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Arguments for `/bin/sh`: pack the folder with tar, send it through ssh and unpack it there.
    /// Every value is passed as its own argument, never pasted into the script, so names with spaces are safe.
    /// The Finder's `.DS_Store` files and the `._*` AppleDouble files (resource forks, which drives formatted for
    /// Windows keep as real files) are left out. The new folder replaces the old one whole.
    static func arguments(parent: String, name: String, login: String, folder: String) -> [String] {
        let script = """
        set -o pipefail
        tar -C "$1" --exclude '.DS_Store' --exclude '._*' -cf - "$2" \
          | ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new -- "$3" "$4"
        """
        let base = folder.hasSuffix("/") ? String(folder.dropLast()) : folder
        let installed = shellQuote(base + "/" + name)
        let stage = shellQuote(base + "/.plugin-studio-stage")
        // Unpacked into a staging folder first, then put in place of the old folder, so files an earlier build had
        // and this one doesn't (a removed library, old skin pictures) don't stay behind. Presets a player saves are
        // in the MPC's own Plugin Presets folder, not in here.
        let remote = "set -e; mkdir -p \(shellQuote(base)); rm -rf \(stage); mkdir -p \(stage); tar -C \(stage) -xf -; "
            + "[ -f \(stage)/\(shellQuote(name))/plugin.json ] || { rm -rf \(stage); echo 'upload incomplete' >&2; exit 3; }; "
            + "rm -rf \(installed); mv \(stage)/\(shellQuote(name)) \(installed); rm -rf \(stage); "
            + #"find \#(installed) \( -name .DS_Store -o -name '._*' \) -exec rm -f {} \;; sync"#
        return ["-c", script, "sh", parent, name, login, remote]
    }
}
