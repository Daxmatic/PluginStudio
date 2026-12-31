//
//  AgentEngine.swift
//  MPC UI Studio
//
//  The agent backend.  `ClaudeCLIEngine` drives the `claude` command line
//  tool today; `AnthropicAPIEngine` is a placeholder behind the same protocol
//  so the API can be added later without touching the UI.
//

import Foundation

// MARK: - Events

nonisolated enum AgentEvent: Sendable {
    case started(sessionID: String)
    case textDelta(String)
    /// A complete assistant text block (only when no deltas were streamed for it).
    case text(String)
    case toolUse(id: String, name: String, summary: String)
    case toolResult(id: String, summary: String, isError: Bool)
    case finished(summary: String, isError: Bool, costUSD: Double?)
    case diagnostics(String)
    case exited(Int32)
}

nonisolated struct AgentRequest: Sendable {
    var prompt: String
    var workingDirectory: URL
    var resumeSessionID: String?
    var toolchain: AgentToolchain
}

/// Plain-value snapshot of the toolchain settings (the settings object itself is main-actor bound).
nonisolated struct AgentToolchain: Sendable {
    var builderSDK: String
    var mpcSDK: String
    var python: String
    var zig: String
    var claude: String
    var projects: String
    var environment: [String: String]
    /// Folder containing the mpc-plugin-dev SKILL.md (the API engine reads it; the CLI engine invokes the skill).
    var skillFolder: String = ""
    /// Text from the AGENTS.md files the user has switched on (empty when none).
    var extraInstructions: String = ""
    /// Files and folders the user attached as reference material (old plugins, code or UI examples).
    /// Readable by the agent, never writable.
    var referencePaths: [String] = []
}

nonisolated protocol AgentEngine: Sendable {
    var displayName: String { get }
    func run(_ request: AgentRequest) -> (events: AsyncStream<AgentEvent>, cancel: @Sendable () -> Void)
}

// MARK: - The mandatory brief

nonisolated enum AgentBrief {

    /// Appended to the CLI's own system prompt.  Makes the skill and both SDKs mandatory.
    static func systemPrompt(_ tc: AgentToolchain) -> String {
        """
        You are the build agent inside Plugin Studio, a macOS app for making Akai MPC plugins.

        MANDATORY WORKFLOW
        1. \(tc.skillFolder.isEmpty
            ? "No skill is configured, so work from the SDKs below."
            : "Before any plugin work, invoke the `mpc-plugin-dev` skill and follow it. It is not optional.")
        2. Follow the Plugin Builder SDK at \(tc.builderSDK) (start with its AGENTS.md) and, for file formats, \
        models and firmware questions, the MPC SDK at \(tc.mpcSDK). Read their skills and docs live; never rely on memory.
        3. Use exactly this toolchain: python3 = \(tc.python), Zig = \(tc.zig). Pass them explicitly where a tool needs a path.
        4. Create plugin projects ONLY inside \(tc.projects), by running the SDK's tools/new_plugin.py with `--dir \(tc.projects)`. \
        Never write projects, build output or test files into either SDK repository, and never edit the SDKs.

        HOW TO TALK TO THE USER
        - The SDK workflow requires the manufacturer name, the proposed plugin name, whether the plugin should support MPE, and \
        where it will run (standalone only, or also the MPC desktop software). If the user's message does not already answer \
        all of these, ask for the missing ones in ONE short message and stop; do not guess or invent defaults.
        - Keep replies short and concrete. Report what was built, which checks passed, and anything not tested on a real MPC.

        HARD RULES
        - Attached reference files and folders (old plugins, code or UI examples) are read-only. Never edit or write into them. \
        Use them only as a description of what to build: rebuild a fresh plugin from scratch in the projects folder following the \
        CURRENT SDK and AGENTS.md rules, and do not carry over old-SDK structure, APIs, workarounds or UI limits that the current docs replace.
        - Never install, update or remove a plugin. Do not run tools/mpc_remote.py or tools/mpc_local.py. When a build is clean, \
        tell the user where the output folder is; Plugin Studio has an Install button the user presses themselves.
        - Radio-button (segment) labels are at most three displayed characters. Where no clear, unique three-character form \
        exists, or there are five or more options, use a knob with `"overlay": "menu"` instead.
        - Every floatParam, logParam and intParam declares its unit explicitly (pass "" for a genuinely unitless value).
        - Tempo sync never adds a second parameter for the same job. A synced time or rate is ONE parameter: with sync off it is \
        set in ms (or Hz), with sync on the same parameter steps through note values (1/4, 1/8 D, 1/16 T...) and shows them \
        through the framework's `formatValue` override; call `requestDisplayUpdate()` when the sync switch changes. Never a \
        separate Division parameter shown or hidden by sync: a Q-Link edits one parameter per page, so two parameters for one \
        job mean controls changing slots and a knob editing the hidden one. Akai's own Delay Sync works this way (one Time knob). \
        Each section that has a time or rate (engine A, engine B, an LFO) gets its own sync switch, so they stay independent.
        - Every instrument project always ships `browser_images/soundsmode.png` (270x110, the Sounds mode tile) and \
        `browser_images/trackedit.png` (64x64, the Track Edit icon), drawn in the plugin's own look with its name. Create them with \
        the SDK's tools/make_tile.py and re-run it after a restyle so they match the UI. A build is not finished without them.
        - Do not call a plugin done until the SDK's build, host_sim test and validate steps pass.
        - The visual design is finished in Plugin Studio's editor: generate a clean ui.json that follows the SDK's UI guidance, \
        and leave custom skinning to the editor unless the user asks otherwise.
        """ + tc.extraInstructions
    }

    /// CLI arguments for a request.
    static func arguments(_ request: AgentRequest) -> [String] {
        var args = [
            "-p", request.prompt,
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages",
            "--permission-mode", "acceptEdits",
            "--append-system-prompt", systemPrompt(request.toolchain),
            "--add-dir", request.toolchain.builderSDK,
            "--add-dir", request.toolchain.mpcSDK,
            "--add-dir", request.toolchain.projects
        ]
        for path in request.toolchain.referencePaths { args += ["--add-dir", path] }
        args += [
            "--allowedTools", "Bash", "Read", "Write", "Edit", "Glob", "Grep", "Skill", "WebSearch", "WebFetch",
            // The user decides what gets installed — never the agent.
            "--disallowedTools", "Bash(*mpc_remote.py*)", "Bash(*mpc_local.py*)"
        ]
        if let id = request.resumeSessionID { args += ["--resume", id] }
        return args
    }
}

// MARK: - Claude CLI engine

nonisolated struct ClaudeCLIEngine: AgentEngine {
    let displayName = "Claude CLI"

    func run(_ request: AgentRequest) -> (events: AsyncStream<AgentEvent>, cancel: @Sendable () -> Void) {
        let (lines, handle) = ProcessRunner.start(
            executable: request.toolchain.claude,
            arguments: AgentBrief.arguments(request),
            directory: request.workingDirectory,
            environment: request.toolchain.environment)

        let events = AsyncStream<AgentEvent> { continuation in
            let task = Task {
                var parser = StreamJSONParser()
                for await event in lines {
                    switch event {
                    case .stdout(let line):
                        for parsed in parser.parse(line: line) { continuation.yield(parsed) }
                    case .stderr(let line):
                        if !line.trimmingCharacters(in: .whitespaces).isEmpty { continuation.yield(.diagnostics(line)) }
                    case .exit(let code):
                        continuation.yield(.exited(code))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { @Sendable _ in task.cancel(); handle.terminate() }
        }
        return (events, { handle.terminate() })
    }
}

/// Translates `--output-format stream-json` lines into `AgentEvent`s.
nonisolated struct StreamJSONParser {
    /// True once text deltas have been streamed for the current assistant message.
    private var deltaSeen = false

    mutating func parse(line: String) -> [AgentEvent] {
        guard let json = try? JSONParser.parse(line), let type = json["type"]?.stringValue else { return [] }
        switch type {
        case "system":
            if json["subtype"]?.stringValue == "init", let id = json["session_id"]?.stringValue { return [.started(sessionID: id)] }
            return []

        case "stream_event":
            let event = json["event"]
            switch event?["type"]?.stringValue {
            case "message_start": deltaSeen = false
            case "content_block_delta":
                if event?["delta"]?["type"]?.stringValue == "text_delta", let text = event?["delta"]?["text"]?.stringValue {
                    deltaSeen = true
                    return [.textDelta(text)]
                }
            default: break
            }
            return []

        case "assistant":
            var out: [AgentEvent] = []
            for block in json["message"]?["content"]?.arrayValue ?? [] {
                switch block["type"]?.stringValue {
                case "text":
                    if !deltaSeen, let text = block["text"]?.stringValue, !text.isEmpty { out.append(.text(text)) }
                case "tool_use":
                    let name = block["name"]?.stringValue ?? "tool"
                    out.append(.toolUse(id: block["id"]?.stringValue ?? UUID().uuidString, name: name,
                                        summary: Self.summary(of: block["input"], tool: name)))
                default: break
                }
            }
            return out

        case "user":
            var out: [AgentEvent] = []
            for block in json["message"]?["content"]?.arrayValue ?? [] where block["type"]?.stringValue == "tool_result" {
                var text = ""
                if let s = block["content"]?.stringValue { text = s }
                else if let parts = block["content"]?.arrayValue { text = parts.compactMap { $0["text"]?.stringValue }.joined(separator: "\n") }
                out.append(.toolResult(id: block["tool_use_id"]?.stringValue ?? "", summary: String(text.prefix(1200)),
                                       isError: block["is_error"]?.boolValue ?? false))
            }
            return out

        case "result":
            return [.finished(summary: json["result"]?.stringValue ?? "",
                              isError: json["is_error"]?.boolValue ?? false,
                              costUSD: json["total_cost_usd"]?.doubleValue)]

        default:
            return []
        }
    }

    /// One readable line describing a tool call.
    private static func summary(of input: JSON?, tool: String) -> String {
        guard let input else { return "" }
        for key in ["command", "file_path", "path", "pattern", "skill", "description"] {
            if let value = input[key]?.stringValue { return String(value.prefix(300)) }
        }
        return ""
    }
}
