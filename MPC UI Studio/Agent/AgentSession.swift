//
//  AgentSession.swift
//  MPC UI Studio
//
//  Chat state for the agent workspace: the transcript, the running process
//  and session resumption.  Drives any `AgentEngine`.
//

import Foundation
import Observation

struct ChatItem: Identifiable, Equatable {
    enum Kind: Equatable {
        case user
        case assistant
        case tool(name: String, status: ToolStatus)
        case notice(isError: Bool)
    }
    enum ToolStatus: Equatable { case running, done, failed }

    let id: UUID
    var kind: Kind
    var text: String
    /// Tool output, shown when the row is expanded.
    var detail: String = ""
    var toolUseID: String?

    init(id: UUID = UUID(), kind: Kind, text: String, detail: String = "", toolUseID: String? = nil) {
        self.id = id; self.kind = kind; self.text = text; self.detail = detail; self.toolUseID = toolUseID
    }
}

/// What the user fills in before the agent starts a new plugin: the questions
/// the SDK workflow requires, asked up front so the agent never has to guess.
struct NewPluginBrief: Equatable {
    enum Kind: String, CaseIterable, Identifiable { case instrument, effect; var id: String { rawValue } }

    var manufacturer = ""
    var name = ""
    var kind: Kind = .instrument
    var mpe = false
    var desktop = false
    var description = ""
    /// Files and folders to rebuild from: old plugin projects, code examples, UI examples.
    var attachments: [URL] = []

    /// Adds URLs, skipping duplicates and anything already inside an attached folder.
    mutating func attach(_ urls: [URL]) {
        for url in urls.map({ $0.standardizedFileURL }) where !attachments.contains(url) {
            if attachments.contains(where: { url.path.hasPrefix($0.path + "/") }) { continue }
            // A newly attached folder replaces attachments it contains.
            attachments.removeAll { $0.path.hasPrefix(url.path + "/") }
            attachments.append(url)
        }
    }

    var isComplete: Bool {
        !manufacturer.trimmingCharacters(in: .whitespaces).isEmpty
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !description.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The prompt section describing attached material (empty when nothing is attached).
    var attachmentSection: String {
        guard !attachments.isEmpty else { return "" }
        let list = attachments.map { url -> String in
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            let suffix = isDir.boolValue ? "/ (folder)" : ""
            return "- \(url.path)\(suffix)"
        }.joined(separator: "\n")
        return """


        Reference material attached by the user (read-only):
        \(list)

        This is an existing plugin, code or UI to rebuild as a FRESH plugin. Read it first to learn what it does: parameters, \
        ranges, units, pages, layout and sound or effect behaviour. Then build the new plugin from scratch with the current \
        SDK's tools and follow the current AGENTS.md rules, including its UI rules. Do not copy old build files, generated files \
        or SDK-version workarounds. Never modify the attached originals, and mention anything you could not carry over.
        """
    }

    var prompt: String {
        """
        Create a new MPC plugin.

        Manufacturer: \(manufacturer)
        Plugin name: \(name)
        Type: \(kind.rawValue)
        MPE: \(mpe ? "yes (per-note pitch bend, pressure and slide)" : "no")
        Where it will run: \(desktop ? "standalone MPCs and the MPC desktop software on this computer (--desktop)" : "standalone MPCs only")

        What it should do:
        \(description)\(attachmentSection)

        The manufacturer, name, MPE and platform answers above are final, so do not ask them again. \
        Build it, test it, and report back. Do not install anything.
        """
    }
}

@Observable
final class AgentSession {

    private(set) var items: [ChatItem] = []
    private(set) var isRunning = false
    private(set) var sessionID: String?
    private(set) var lastCost: Double?
    /// Folder the agent works in; becomes the project folder once one is chosen.
    var workingDirectory: URL

    @ObservationIgnored private var cancelCurrent: (@Sendable () -> Void)?
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var streamingIndex: Int?
    @ObservationIgnored private var lastDiagnostics: [String] = []
    /// Attached reference paths for this conversation; follow-up messages keep read access to them.
    @ObservationIgnored private var referencePaths: [String] = []
    /// How many items are already in the plugin's AGENT-LOG.md, and when the current run began.
    @ObservationIgnored private var loggedCount = 0
    @ObservationIgnored private var runStarted = Date()
    /// The log file the last finished run was written to.
    private(set) var lastLogURL: URL?

    /// Called when a run has finished and changed a plugin, with that plugin's folder (the Studio loads it).
    @ObservationIgnored var onProjectChanged: ((URL) -> Void)?

    var engine: any AgentEngine = ClaudeCLIEngine()
    /// Engine choice, model and API key (Keychain).
    let settings = AgentSettings()
    @ObservationIgnored private let apiConversations = APIConversations()

    /// The engine for the next request, following the setting.
    private var activeEngine: any AgentEngine {
        switch settings.engine {
        case .cli: engine
        case .api: AnthropicAPIEngine(apiKey: settings.apiKey ?? "", model: settings.model, conversations: apiConversations)
        }
    }

    init(workingDirectory: URL) { self.workingDirectory = workingDirectory }

    // MARK: Actions

    func send(_ text: String, toolchain: ToolchainConfig) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRunning else { return }
        items.append(ChatItem(kind: .user, text: trimmed))
        start(prompt: trimmed, toolchain: toolchain)
    }

    func startNewPlugin(_ brief: NewPluginBrief, toolchain: ToolchainConfig) {
        guard !isRunning else { return }
        var summary = "New \(brief.kind.rawValue): \(brief.name) by \(brief.manufacturer)\n\(brief.description)"
        if !brief.attachments.isEmpty {
            summary += "\nAttached: " + brief.attachments.map(\.lastPathComponent).joined(separator: ", ")
        }
        items.append(ChatItem(kind: .user, text: summary))
        referencePaths = brief.attachments.map(\.path)
        start(prompt: brief.prompt, toolchain: toolchain)
    }

    func stop() {
        cancelCurrent?()
        runTask?.cancel()
        finishStreaming()
        isRunning = false
        items.append(ChatItem(kind: .notice(isError: false), text: "Stopped."))
    }

    func reset() {
        stop()
        items.removeAll()
        loggedCount = 0
        sessionID = nil
        lastCost = nil
    }

    // MARK: Running

    private func start(prompt: String, toolchain: ToolchainConfig) {
        let snapshot = AgentToolchain(
            builderSDK: toolchain.builderSDKPath, mpcSDK: toolchain.mpcSDKPath, python: toolchain.pythonPath,
            zig: toolchain.zigPath, claude: toolchain.claudePath, projects: toolchain.projectsPath,
            environment: toolchain.childEnvironment, skillFolder: toolchain.devSkillPath,
            extraInstructions: settings.instructions.promptText(), referencePaths: referencePaths)
        try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        // Say which AGENTS.md files are in play, so runs with and without them can be compared.
        let active = settings.instructions.active
        if sessionID == nil, !snapshot.extraInstructions.isEmpty {
            items.append(ChatItem(kind: .notice(isError: false),
                                  text: "Using \(active.count) AGENTS.md file\(active.count == 1 ? "" : "s"): " + active.map { "\($0.location)/\($0.name)" }.joined(separator: ", ")))
        }
        // A session id belongs to one engine; switching engines starts a fresh conversation.
        if let id = sessionID, id.hasPrefix("api-") != (settings.engine == .api) { sessionID = nil }
        let request = AgentRequest(prompt: prompt, workingDirectory: workingDirectory,
                                   resumeSessionID: sessionID, toolchain: snapshot)
        let (events, cancel) = activeEngine.run(request)
        cancelCurrent = cancel
        isRunning = true
        runStarted = Date()
        runTask = Task { [weak self] in
            for await event in events { self?.handle(event) }
            self?.finishRun()
        }
    }

    private func finishRun() {
        finishStreaming()
        isRunning = false
        cancelCurrent = nil
        writeLog()
        if let folder = AgentLog.changedProject(workingDirectory: workingDirectory, since: runStarted) { onProjectChanged?(folder) }
    }

    /// Save this run's conversation as AGENT-LOG.md in the plugin's folder, as memory for later runs.
    private func writeLog() {
        guard items.count > loggedCount else { return }
        let fresh = items[loggedCount...]
        // Without a plugin folder yet (the agent only asked a question) the items stay unlogged for the next run.
        guard let folder = AgentLog.projectFolder(workingDirectory: workingDirectory, since: runStarted),
              let url = AgentLog.append(fresh, to: folder) else { return }
        lastLogURL = url
        items.append(ChatItem(kind: .notice(isError: false), text: "Conversation saved to \(url.path)"))
        loggedCount = items.count
    }

    private func finishStreaming() { streamingIndex = nil }

    // MARK: Event handling

    private func handle(_ event: AgentEvent) {
        switch event {
        case .started(let id):
            sessionID = id

        case .textDelta(let delta):
            if let i = streamingIndex, items.indices.contains(i) {
                items[i].text += delta
            } else {
                items.append(ChatItem(kind: .assistant, text: delta))
                streamingIndex = items.count - 1
            }

        case .text(let text):
            finishStreaming()
            items.append(ChatItem(kind: .assistant, text: text))

        case .toolUse(let id, let name, let summary):
            finishStreaming()
            items.append(ChatItem(kind: .tool(name: name, status: .running), text: summary, toolUseID: id))

        case .toolResult(let id, let summary, let isError):
            if let i = items.lastIndex(where: { $0.toolUseID == id }), case .tool(let name, _) = items[i].kind {
                items[i].kind = .tool(name: name, status: isError ? .failed : .done)
                items[i].detail = summary
            }

        case .finished(let summary, let isError, let cost):
            finishStreaming()
            lastCost = cost
            // The final result repeats the last assistant message; only surface errors.
            if isError { items.append(ChatItem(kind: .notice(isError: true), text: summary.isEmpty ? "The agent reported an error." : summary)) }

        case .diagnostics(let line):
            // Keep stderr out of the transcript unless the run fails; it is noisy.
            lastDiagnostics.append(line)
            if lastDiagnostics.count > 40 { lastDiagnostics.removeFirst() }

        case .exited(let code):
            finishStreaming()
            if code != 0, !items.contains(where: { if case .notice(true) = $0.kind { true } else { false } }) {
                let tail = lastDiagnostics.suffix(4).joined(separator: "\n")
                items.append(ChatItem(kind: .notice(isError: true),
                                      text: "The claude process exited with status \(code).\(tail.isEmpty ? "" : "\n" + tail)"))
            }
        }
    }
}
