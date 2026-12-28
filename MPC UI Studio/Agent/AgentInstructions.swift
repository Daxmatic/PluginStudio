//
//  AgentInstructions.swift
//  MPC UI Studio
//
//  AGENTS.md files the user has imported as extra guidance for the build agent.
//  Each file can be switched on or off on its own, and all of them at once, so
//  the effect on the agent's work can be compared. Files are read each time the
//  agent starts a turn, so edits take effect without re-importing.
//

import Foundation
import Observation

struct InstructionFile: Codable, Identifiable, Hashable {
    var path: String
    var enabled: Bool = true
    var id: String { path }

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
    /// Folder name shown under the file name, so several AGENTS.md files can be told apart.
    var location: String { url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
    var exists: Bool { FileManager.default.isReadableFile(atPath: path) }
}

@Observable
final class AgentInstructions {

    private static let filesKey = "agent.instructionFiles"
    private static let masterKey = "agent.instructionsEnabled"

    /// Largest amount of text taken from one file, so a huge file cannot flood the prompt.
    nonisolated static let maxCharactersPerFile = 40_000

    private let defaults: UserDefaults

    var files: [InstructionFile] {
        didSet { save() }
    }
    /// Master switch: off means no AGENTS.md text is sent at all.
    var enabled: Bool {
        didSet { defaults.set(enabled, forKey: Self.masterKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.filesKey),
           let saved = try? JSONDecoder().decode([InstructionFile].self, from: data) {
            files = saved
        } else {
            files = []
        }
        enabled = defaults.object(forKey: Self.masterKey) as? Bool ?? true
    }

    private func save() {
        if let data = try? JSONEncoder().encode(files) { defaults.set(data, forKey: Self.filesKey) }
    }

    // MARK: Editing the list

    /// Adds a file, or the AGENTS.md inside a folder. Returns false when there is nothing to add.
    @discardableResult
    func add(_ url: URL) -> Bool {
        guard let file = Self.resolve(url), !files.contains(where: { $0.path == file.path }) else { return false }
        files.append(InstructionFile(path: file.path))
        return true
    }

    func remove(_ file: InstructionFile) { files.removeAll { $0.path == file.path } }

    func setEnabled(_ on: Bool, for file: InstructionFile) {
        guard let i = files.firstIndex(where: { $0.path == file.path }) else { return }
        files[i].enabled = on
    }

    /// Files that will actually be sent: master switch on, file ticked and readable.
    var active: [InstructionFile] { enabled ? files.filter { $0.enabled && $0.exists } : [] }

    /// AGENTS.md files found in the given folders that are not in the list yet.
    func suggestions(in folders: [String]) -> [URL] {
        var seen = Set(files.map(\.path))
        var found: [URL] = []
        for folder in folders where !folder.isEmpty {
            let candidate = URL(fileURLWithPath: folder).appending(path: "AGENTS.md")
            guard FileManager.default.isReadableFile(atPath: candidate.path), seen.insert(candidate.path).inserted else { continue }
            found.append(candidate)
        }
        return found
    }

    /// A file stays as it is; a folder becomes the AGENTS.md inside it.
    nonisolated static func resolve(_ url: URL) -> URL? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue {
            let inner = url.appending(path: "AGENTS.md")
            return FileManager.default.isReadableFile(atPath: inner.path) ? inner : nil
        }
        return url
    }

    // MARK: Prompt text

    /// The text added to the agent's system prompt (empty when nothing is active).
    func promptText() -> String { Self.promptText(for: active.map(\.path)) }

    nonisolated static func promptText(for paths: [String]) -> String {
        var sections: [String] = []
        for path in paths {
            guard let data = FileManager.default.contents(atPath: path),
                  var text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            if text.count > maxCharactersPerFile {
                text = String(text.prefix(maxCharactersPerFile)) + "\n[…cut: the file is longer than \(maxCharactersPerFile) characters]"
            }
            sections.append("--- \(path) ---\n\(text)")
        }
        guard !sections.isEmpty else { return "" }
        return """

        ADDITIONAL INSTRUCTIONS (AGENTS.md files imported by the user)
        Follow these as project guidance. If anything here conflicts with the MANDATORY WORKFLOW or HARD RULES above, \
        the workflow and hard rules win.

        \(sections.joined(separator: "\n\n"))
        """
    }
}
