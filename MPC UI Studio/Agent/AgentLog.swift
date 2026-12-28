//
//  AgentLog.swift
//  MPC UI Studio
//
//  Writes the agent conversation into the plugin's own folder as AGENT-LOG.md, so it can be attached
//  to a later agent run as the project's memory (what was asked, what was built, what was left open).
//

import Foundation

nonisolated enum AgentLog {

    static let fileName = "AGENT-LOG.md"

    /// The plugin folder a run belongs to: the working directory when it is a plugin, otherwise the plugin
    /// folder inside it that changed since the run started (a freshly created or edited project).
    static func projectFolder(workingDirectory: URL, since start: Date) -> URL? {
        let fm = FileManager.default
        func isPlugin(_ url: URL) -> Bool { fm.fileExists(atPath: url.appending(path: "plugin.json").path) }
        if isPlugin(workingDirectory) { return workingDirectory }
        let items = (try? fm.contentsOfDirectory(at: workingDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let candidates = items.filter(isPlugin).compactMap { url -> (URL, Date)? in
            // plugin.json and src/ are what a run creates or edits; the folder date alone also moves on builds.
            let dates = ["plugin.json", "ui.json", "src"].compactMap {
                try? url.appending(path: $0).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            }
            guard let newest = dates.max(), newest >= start.addingTimeInterval(-1) else { return nil }
            return (url, newest)
        }
        return candidates.max { $0.1 < $1.1 }?.0
    }

    /// Markdown for the items of one run.
    static func markdown(_ items: ArraySlice<ChatItem>, date: Date = Date()) -> String {
        var out = "## Run \(ISO8601DateFormatter().string(from: date))\n\n"
        for item in items {
            switch item.kind {
            case .user:
                out += "### You\n\(item.text)\n\n"
            case .assistant:
                out += "### Agent\n\(item.text)\n\n"
            case .tool(let name, let status):
                let mark: String
                if case .failed = status { mark = " (failed)" } else { mark = "" }
                out += "- `\(name)`\(mark): \(item.text.replacingOccurrences(of: "\n", with: " ").prefix(240))\n"
            case .notice(let isError):
                out += "\n> \(isError ? "Error: " : "")\(item.text)\n\n"
            }
        }
        return out
    }

    /// Append a run to <folder>/AGENT-LOG.md (created with an explanatory header).
    @discardableResult
    static func append(_ items: ArraySlice<ChatItem>, to folder: URL, date: Date = Date()) -> URL? {
        guard !items.isEmpty else { return nil }
        let url = folder.appending(path: fileName)
        let header = """
        # Agent log: \(folder.lastPathComponent)

        The conversation with the build agent for this plugin, newest run last. Attach this file (or the folder) \
        to a later agent run to give it the history of this plugin: what was asked, what was built and what is still open.


        """
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? header
        do {
            try (existing + markdown(items, date: date)).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { return nil }
    }
}
