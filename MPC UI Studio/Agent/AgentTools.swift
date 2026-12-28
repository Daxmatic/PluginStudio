//
//  AgentTools.swift
//  MPC UI Studio
//
//  The tools the Anthropic API engine gives the model. They mirror what the
//  CLI engine is allowed to do, with the same boundaries:
//   • read:  the two SDKs, the skill folder and the projects folder
//   • write: the projects folder only (never an SDK repository)
//   • run:   shell commands, except the SDK's install tools, which only the
//            user may run from the Build screen
//

import Foundation

nonisolated struct AgentTools: Sendable {

    struct Output: Sendable {
        var text: String
        var isError = false
    }

    let toolchain: AgentToolchain
    let workingDirectory: URL

    static let maxOutput = 30_000
    static let commandTimeout: Double = 600

    // MARK: Definitions sent to the API

    static var definitions: [JSON] {
        func tool(_ name: String, _ description: String, _ properties: [(String, String, String)], required: [String]) -> JSON {
            let props = JSON.object(JSONObject(pairs: properties.map { name, type, text in
                (name, .object(JSONObject(pairs: [("type", .string(type)), ("description", .string(text))])))
            }))
            return .object(JSONObject(pairs: [
                ("name", .string(name)),
                ("description", .string(description)),
                ("input_schema", .object(JSONObject(pairs: [
                    ("type", .string("object")), ("properties", props),
                    ("required", .array(required.map { .string($0) }))
                ])))
            ]))
        }
        return [
            tool("read_file", "Read a text file. Returns its contents (long files are cut). Use absolute paths.",
                 [("path", "string", "Absolute path of the file"),
                  ("offset", "integer", "First line to return, starting at 1 (optional)"),
                  ("limit", "integer", "Number of lines to return (optional)")], required: ["path"]),
            tool("write_file", "Create or overwrite a file inside the projects folder. Parent folders are created.",
                 [("path", "string", "Absolute path inside the projects folder"),
                  ("content", "string", "Complete file contents")], required: ["path", "content"]),
            tool("edit_file", "Replace text in a file inside the projects folder. old_string must match exactly and be unique unless replace_all is true.",
                 [("path", "string", "Absolute path inside the projects folder"),
                  ("old_string", "string", "Exact text to replace"),
                  ("new_string", "string", "Replacement text"),
                  ("replace_all", "boolean", "Replace every occurrence (optional)")], required: ["path", "old_string", "new_string"]),
            tool("list_dir", "List the entries of a folder. Folders end with /.",
                 [("path", "string", "Absolute folder path")], required: ["path"]),
            tool("run_command", "Run a shell command (zsh) and return its output and exit status. Use for the SDK's python tools, builds, grep and find.",
                 [("command", "string", "The command line"),
                  ("cwd", "string", "Working directory (optional, defaults to the agent's folder)")], required: ["command"])
        ]
    }

    // MARK: Boundaries

    var readRoots: [URL] {
        ([toolchain.builderSDK, toolchain.mpcSDK, toolchain.projects, toolchain.skillFolder] + toolchain.referencePaths)
            .filter { !$0.isEmpty }.map { Self.canonical(URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) }
    }

    var writeRoots: [URL] {
        [toolchain.projects].filter { !$0.isEmpty }.map { Self.canonical(URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) }
    }

    static func canonical(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }

    /// Resolve `path` (relative paths are relative to the working directory) and require it inside one of `roots`.
    func resolve(_ path: String, within roots: [URL]) -> URL? {
        let expanded = (path as NSString).expandingTildeInPath
        let base = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : workingDirectory.appending(path: expanded)
        let url = Self.canonical(base)
        for root in roots where url.path == root.path || url.path.hasPrefix(root.path + "/") { return url }
        return nil
    }

    /// The SDK's install tools belong to the user; the agent never runs them.
    static func isCommandAllowed(_ command: String) -> Bool {
        let lower = command.lowercased()
        return !(lower.contains("mpc_remote") || lower.contains("mpc_local"))
    }

    // MARK: Summaries

    func summary(name: String, input: JSON) -> String {
        for key in ["command", "path"] { if let v = input[key]?.stringValue { return String(v.prefix(300)) } }
        return ""
    }

    // MARK: Execute

    func execute(name: String, input: JSON) async -> Output {
        switch name {
        case "read_file": return readFile(input)
        case "write_file": return writeFile(input)
        case "edit_file": return editFile(input)
        case "list_dir": return listDir(input)
        case "run_command": return await runCommand(input)
        default: return Output(text: "Unknown tool “\(name)”.", isError: true)
        }
    }

    private func denied(_ path: String, writing: Bool) -> Output {
        Output(text: writing
               ? "Not allowed: “\(path)” is outside the projects folder. Projects, build output and test files go only inside \(toolchain.projects); the SDK repositories are read-only."
               : "Not allowed: “\(path)” is outside the SDKs, the skill folder and the projects folder.",
               isError: true)
    }

    private func readFile(_ input: JSON) -> Output {
        guard let path = input["path"]?.stringValue else { return Output(text: "path is required.", isError: true) }
        guard let url = resolve(path, within: readRoots) else { return denied(path, writing: false) }
        guard let data = try? Data(contentsOf: url) else { return Output(text: "Cannot read \(path).", isError: true) }
        guard let text = String(data: data, encoding: .utf8) else { return Output(text: "\(path) is not a UTF-8 text file (\(data.count) bytes).", isError: true) }

        var lines = text.components(separatedBy: "\n")
        let offset = max(1, input["offset"]?.intValue ?? 1)
        if offset > 1 { lines = Array(lines.dropFirst(offset - 1)) }
        if let limit = input["limit"]?.intValue, limit > 0 { lines = Array(lines.prefix(limit)) }
        var result = lines.joined(separator: "\n")
        if result.count > Self.maxOutput {
            result = String(result.prefix(Self.maxOutput)) + "\n… cut at \(Self.maxOutput) characters; read again with offset/limit for the rest."
        }
        return Output(text: result)
    }

    private func writeFile(_ input: JSON) -> Output {
        guard let path = input["path"]?.stringValue, let content = input["content"]?.stringValue else {
            return Output(text: "path and content are required.", isError: true)
        }
        guard let url = resolve(path, within: writeRoots) else { return denied(path, writing: true) }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url, options: .atomic)
            return Output(text: "Wrote \(content.utf8.count) bytes to \(url.path).")
        } catch {
            return Output(text: "Could not write \(path): \(error.localizedDescription)", isError: true)
        }
    }

    private func editFile(_ input: JSON) -> Output {
        guard let path = input["path"]?.stringValue, let old = input["old_string"]?.stringValue,
              let new = input["new_string"]?.stringValue else {
            return Output(text: "path, old_string and new_string are required.", isError: true)
        }
        guard let url = resolve(path, within: writeRoots) else { return denied(path, writing: true) }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return Output(text: "Cannot read \(path).", isError: true) }
        guard !old.isEmpty else { return Output(text: "old_string must not be empty.", isError: true) }
        let count = text.components(separatedBy: old).count - 1
        if count == 0 { return Output(text: "old_string was not found in \(path).", isError: true) }
        let all = input["replace_all"] == .bool(true)
        if count > 1, !all {
            return Output(text: "old_string appears \(count) times in \(path). Add surrounding text to make it unique, or set replace_all.", isError: true)
        }
        let updated = all ? text.replacingOccurrences(of: old, with: new) : text.replacingOccurrences(of: old, with: new, options: [], range: text.range(of: old))
        do {
            try Data(updated.utf8).write(to: url, options: .atomic)
            return Output(text: "Replaced \(all ? count : 1) occurrence\(all && count != 1 ? "s" : "") in \(url.path).")
        } catch {
            return Output(text: "Could not write \(path): \(error.localizedDescription)", isError: true)
        }
    }

    private func listDir(_ input: JSON) -> Output {
        guard let path = input["path"]?.stringValue else { return Output(text: "path is required.", isError: true) }
        guard let url = resolve(path, within: readRoots) else { return denied(path, writing: false) }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
            return Output(text: "Cannot list \(path).", isError: true)
        }
        let lines = names.sorted().map { name -> String in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.appending(path: name).path, isDirectory: &isDirectory)
            return isDirectory.boolValue ? name + "/" : name
        }
        return Output(text: lines.isEmpty ? "(empty)" : lines.joined(separator: "\n"))
    }

    private func runCommand(_ input: JSON) async -> Output {
        guard let command = input["command"]?.stringValue, !command.trimmingCharacters(in: .whitespaces).isEmpty else {
            return Output(text: "command is required.", isError: true)
        }
        guard Self.isCommandAllowed(command) else {
            return Output(text: "Blocked: installing, updating or removing plugins on an MPC is the user's decision. Tell them the build output folder; Plugin Studio has an Install button.", isError: true)
        }
        var directory = workingDirectory
        if let cwd = input["cwd"]?.stringValue {
            guard let resolved = resolve(cwd, within: readRoots) else { return denied(cwd, writing: false) }
            directory = resolved
        }

        let (stream, handle) = ProcessRunner.start(executable: "/bin/zsh", arguments: ["-c", command],
                                                   directory: directory, environment: toolchain.environment)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(Self.commandTimeout))
            if !Task.isCancelled { handle.terminate() }
        }
        var lines: [String] = []
        var size = 0
        var status: Int32 = -1
        for await event in stream {
            switch event {
            case .stdout(let line), .stderr(let line):
                size += line.count + 1
                if size <= Self.maxOutput * 2 { lines.append(line) }
            case .exit(let code): status = code
            }
        }
        timeout.cancel()

        var text = lines.joined(separator: "\n")
        if text.count > Self.maxOutput { text = "… earlier output cut …\n" + String(text.suffix(Self.maxOutput)) }
        text += (text.isEmpty ? "" : "\n") + "[exit status \(status)]"
        return Output(text: text, isError: status != 0)
    }
}
