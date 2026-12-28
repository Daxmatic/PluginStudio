//
//  ToolchainConfig.swift
//  MPC UI Studio
//
//  The mandatory setup: SDK locations, skills, python3, Zig and the claude
//  CLI.  Every item is validated for real (versions are read, a Zig
//  cross-compile is attempted) and the agent/build features stay locked
//  until the required checks pass.
//

import Foundation
import Observation

enum ToolchainItem: String, CaseIterable, Identifiable {
    case builderSDK, mpcSDK, skills, python, zig, claude, projects
    var id: String { rawValue }

    var title: String {
        switch self {
        case .builderSDK: "Plugin Builder SDK"
        case .mpcSDK: "MPC SDK"
        case .skills: "Skills"
        case .python: "Python 3"
        case .zig: "Zig (cross-compiler)"
        case .claude: "Claude CLI (agent)"
        case .projects: "Plugin projects folder"
        }
    }

    var symbol: String {
        switch self {
        case .builderSDK: "shippingbox"
        case .mpcSDK: "books.vertical"
        case .skills: "sparkles"
        case .python: "chevron.left.forwardslash.chevron.right"
        case .zig: "cpu"
        case .claude: "bubble.left.and.text.bubble.right"
        case .projects: "folder"
        }
    }

    /// Needed before the agent may run.  Claude is needed for the agent only; the skill is optional.
    var isRequiredForBuilding: Bool { self != .claude && self != .skills }
}

enum CheckState: Equatable {
    case unchecked
    case checking
    case ok(String)
    case failed(String)

    var isOK: Bool { if case .ok = self { true } else { false } }
    var isChecking: Bool { self == .checking }
    var detail: String {
        switch self {
        case .unchecked: "Not checked yet"
        case .checking: "Checking…"
        case .ok(let s), .failed(let s): s
        }
    }
}

@Observable
final class ToolchainConfig {

    // MARK: Persisted paths

    var builderSDKPath: String { didSet { save("builderSDKPath", builderSDKPath) } }
    var mpcSDKPath: String { didSet { save("mpcSDKPath", mpcSDKPath) } }
    var devSkillPath: String { didSet { save("devSkillPath", devSkillPath) } }
    var pythonPath: String { didSet { save("pythonPath", pythonPath) } }
    var zigPath: String { didSet { save("zigPath", zigPath) } }
    var claudePath: String { didSet { save("claudePath", claudePath) } }
    var projectsPath: String { didSet { save("projectsPath", projectsPath) } }
    /// Your name or brand: the default manufacturer for new plugins and MIDI controller scripts.
    var manufacturer: String { didSet { save("manufacturer", manufacturer) } }

    // MARK: Results

    private(set) var states: [ToolchainItem: CheckState] = [:]
    private(set) var skillNames: [String] = []

    private let defaults = UserDefaults.standard

    init() {
        let d = UserDefaults.standard
        let home = NSHomeDirectory()
        builderSDKPath = d.string(forKey: "builderSDKPath") ?? "\(home)/Development/sdks/mpc-plugin-builder-sdk"
        mpcSDKPath = d.string(forKey: "mpcSDKPath") ?? "\(home)/Development/sdks/mpc-sdk"
        devSkillPath = d.string(forKey: "devSkillPath")
            ?? "\(home)/Library/Developer/Xcode/CodingAssistant/AgentPlugins/mpc-plugin-dev/mpc-plugin-dev"
        pythonPath = d.string(forKey: "pythonPath") ?? ""
        zigPath = d.string(forKey: "zigPath") ?? ""
        claudePath = d.string(forKey: "claudePath") ?? ""
        projectsPath = d.string(forKey: "projectsPath") ?? "\(home)/Development/projects/audio/mpc-plugins"
        manufacturer = d.string(forKey: "manufacturer") ?? ""
        for item in ToolchainItem.allCases { states[item] = .unchecked }
    }

    private func save(_ key: String, _ value: String) { defaults.set(value, forKey: key) }

    // MARK: Derived

    func state(_ item: ToolchainItem) -> CheckState { states[item] ?? .unchecked }

    /// Everything required to create and build plugins is green.
    var isReadyForBuilding: Bool {
        ToolchainItem.allCases.filter(\.isRequiredForBuilding).allSatisfy { state($0).isOK }
    }

    /// Ready to run the agent: building tools plus the claude CLI.
    var isReadyForAgent: Bool { isReadyForBuilding && state(.claude).isOK }

    var builderSDKURL: URL { URL(fileURLWithPath: builderSDKPath) }
    var mpcSDKURL: URL { URL(fileURLWithPath: mpcSDKPath) }
    var projectsURL: URL { URL(fileURLWithPath: projectsPath) }

    /// Environment passed to every child process so SDK tools use the chosen toolchain.
    var childEnvironment: [String: String] {
        var env: [String: String] = [
            "MPC_BUILDER_SDK": builderSDKPath,
            "MPC_SDK": mpcSDKPath,
            "MPC_PROJECTS": projectsPath
        ]
        // Zig writes its cache under ~/.cache/zig by default. A tool process that may only write inside the
        // projects folder (the agent's shell) fails there with PermissionDenied, so keep the cache in the
        // projects folder, which every build and agent run may write.
        if let cache = Self.zigCacheFolder(projects: projectsPath) {
            env["ZIG_GLOBAL_CACHE_DIR"] = cache + "/global"
            env["ZIG_LOCAL_CACHE_DIR"] = cache + "/local"
        }
        var prefix: [String] = []
        if !pythonPath.isEmpty { env["PYTHON3"] = pythonPath; prefix.append((pythonPath as NSString).deletingLastPathComponent) }
        if !zigPath.isEmpty { env["ZIG"] = zigPath; prefix.append((zigPath as NSString).deletingLastPathComponent) }
        if !prefix.isEmpty {
            let base = ProcessRunner.environment()["PATH"] ?? ""
            env["PATH"] = (prefix + [base]).joined(separator: ":")
        }
        return env
    }

    /// Where Zig's compiler cache lives: inside the projects folder (nil when none is set).
    nonisolated static func zigCacheFolder(projects: String) -> String? {
        let trimmed = projects.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return ((trimmed as NSString).expandingTildeInPath as NSString).appendingPathComponent(".zig-cache")
    }

    // MARK: Detection

    /// Fill in python, zig and claude from the login shell when unset.
    func autoDetect() async {
        if pythonPath.isEmpty, let p = await locate("python3") { pythonPath = p }
        if zigPath.isEmpty, let p = await locate("zig") { zigPath = p }
        if claudePath.isEmpty, let p = await locate("claude") { claudePath = p }
    }

    private func locate(_ tool: String) async -> String? {
        let result = await ProcessRunner.login("command -v \(tool)")
        let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.ok && path.hasPrefix("/") ? path : nil
    }

    // MARK: Validation

    func validateAll() async {
        await autoDetect()
        for item in ToolchainItem.allCases { states[item] = .checking }
        for item in ToolchainItem.allCases { await validate(item) }
    }

    func validate(_ item: ToolchainItem) async {
        states[item] = .checking
        switch item {
        case .builderSDK: states[item] = checkBuilderSDK()
        case .mpcSDK: states[item] = checkMPCSDK()
        case .skills: states[item] = checkSkills()
        case .python: states[item] = await checkPython()
        case .zig: states[item] = await checkZig()
        case .claude: states[item] = await checkClaude()
        case .projects: states[item] = checkProjects()
        }
    }

    private func exists(_ path: String, directory: Bool? = nil) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return false }
        return directory.map { $0 == isDir.boolValue } ?? true
    }

    private func checkBuilderSDK() -> CheckState {
        let base = builderSDKPath
        guard exists(base, directory: true) else { return .failed("Folder not found") }
        for required in ["AGENTS.md", "tools/build.py", "tools/new_plugin.py", "docs/ui-reference.md"] {
            guard exists("\(base)/\(required)") else { return .failed("Missing \(required) — is this the plugin builder SDK?") }
        }
        let version = (try? String(contentsOfFile: "\(base)/VERSION", encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        return .ok("Version \(version)")
    }

    private func checkMPCSDK() -> CheckState {
        guard exists(mpcSDKPath, directory: true) else { return .failed("Folder not found") }
        guard exists("\(mpcSDKPath)/AGENTS.md") else { return .failed("Missing AGENTS.md — is this the MPC SDK?") }
        return .ok("Found")
    }

    /// The skill is optional: an empty path is fine. A path that is filled in must point at a SKILL.md.
    private func checkSkills() -> CheckState {
        var sdkSkills: [String] = []
        let skillsDir = "\(builderSDKPath)/.agents/skills"
        if let entries = try? FileManager.default.contentsOfDirectory(atPath: skillsDir) {
            sdkSkills = entries.filter { exists("\(skillsDir)/\($0)/SKILL.md") }.sorted()
        }
        let path = devSkillPath.trimmingCharacters(in: .whitespaces)
        if path.isEmpty {
            skillNames = sdkSkills
            return .ok(sdkSkills.isEmpty ? "Optional: no skill configured"
                                         : "Optional: no mpc-plugin-dev skill configured (\(sdkSkills.count) SDK skills found)")
        }
        guard exists("\(path)/SKILL.md") else {
            skillNames = sdkSkills
            return .failed("No SKILL.md at this path. Clear the field to go without the skill")
        }
        skillNames = ["mpc-plugin-dev"] + sdkSkills
        return .ok(sdkSkills.isEmpty ? "mpc-plugin-dev skill found" : "mpc-plugin-dev + \(sdkSkills.count) SDK skills")
    }

    private func checkPython() async -> CheckState {
        guard !pythonPath.isEmpty, exists(pythonPath) else { return .failed("python3 not found — choose its path") }
        let version = await ProcessRunner.run(executable: pythonPath, arguments: ["--version"])
        guard version.ok else { return .failed("Could not run python3: \(version.combined)") }
        // The SDK tools must actually start with this interpreter.
        let tool = await ProcessRunner.run(executable: pythonPath, arguments: ["-I", "\(builderSDKPath)/tools/build.py", "--help"],
                                           directory: builderSDKURL)
        guard tool.ok else { return .failed("\(version.combined), but the SDK build tool failed to start") }
        // tools/preview_ui.py (a mandatory SDK step) needs Pillow.
        let pillow = await ProcessRunner.run(executable: pythonPath, arguments: ["-I", "-c", "import PIL; print(PIL.__version__)"])
        guard pillow.ok else {
            return .failed("\(version.combined), but Pillow is missing, which tools/preview_ui.py needs. Install it with: \(pythonPath) -m pip install Pillow")
        }
        return .ok("\(version.combined) · Pillow \(pillow.combined)")
    }

    /// Runs `pip install Pillow` for the chosen interpreter. Only ever started by an explicit button press.
    func installPillow() async -> String {
        guard !pythonPath.isEmpty else { return "Choose python3 first." }
        let result = await ProcessRunner.run(executable: pythonPath, arguments: ["-m", "pip", "install", "Pillow"])
        await validate(.python)
        if result.ok { return "Pillow installed." }
        // Homebrew and system Pythons refuse global installs (PEP 668); say what to do instead of forcing it.
        return "pip could not install Pillow:\n\(result.combined.suffix(600))\n\nIf Python is “externally managed”, create a virtual environment and choose its python3 here."
    }

    private func checkZig() async -> CheckState {
        guard !zigPath.isEmpty, exists(zigPath) else { return .failed("zig not found — choose its path") }
        let version = await ProcessRunner.run(executable: zigPath, arguments: ["version"])
        guard version.ok else { return .failed("Could not run zig: \(version.combined)") }

        // Prove it can cross-compile for the MPC's ARM targets.
        let dir = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-zig-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try "int mpc_probe(void){return 42;}\n".write(to: dir.appending(path: "probe.c"), atomically: true, encoding: .utf8)
        } catch { return .failed("Could not create a temporary folder: \(error.localizedDescription)") }

        for (label, target) in [("arm64", "aarch64-linux-gnu"), ("arm32", "arm-linux-gnueabihf")] {
            let result = await ProcessRunner.run(
                executable: zigPath,
                arguments: ["cc", "-target", target, "-c", "probe.c", "-o", "probe-\(label).o"],
                directory: dir
            )
            guard result.ok else { return .failed("zig \(version.combined) cannot build for \(label): \(result.combined)") }
        }
        return .ok("zig \(version.combined) — arm64 and arm32 cross-compile OK")
    }

    private func checkClaude() async -> CheckState {
        guard !claudePath.isEmpty, exists(claudePath) else { return .failed("claude CLI not found — choose its path") }
        let result = await ProcessRunner.run(executable: claudePath, arguments: ["--version"])
        return result.ok ? .ok(result.combined) : .failed(result.combined)
    }

    private func checkProjects() -> CheckState {
        if exists(projectsPath, directory: true) {
            return FileManager.default.isWritableFile(atPath: projectsPath)
                ? .ok("Writable")
                : .failed("Folder is not writable")
        }
        // Offer to create it implicitly: fine as long as the parent exists.
        let parent = (projectsPath as NSString).deletingLastPathComponent
        return exists(parent, directory: true)
            ? .ok("Will be created on first use")
            : .failed("Folder and its parent do not exist")
    }
}
