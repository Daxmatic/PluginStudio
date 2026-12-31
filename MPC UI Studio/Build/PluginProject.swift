//
//  PluginProject.swift
//  MPC UI Studio
//
//  One plugin project folder, and where its user interface really comes from.
//
//  The Plugin Builder SDK builds the touch UI one of two ways:
//    • generated: <project>/ui.json is turned into "Plugin Skins" inside the build output;
//    • hand-written: if <project>/skins/ exists it is copied into the output as it is,
//      and ui.json is not used at all.
//  The Studio edits <project>/skins/ (hand-written) or ui.json, never the build output,
//  because every build deletes and recreates the output.
//

import Foundation

nonisolated struct PluginProject: Sendable {
    let root: URL

    enum UISource: Equatable, Sendable {
        /// No UI at all yet.
        case none
        /// Built from ui.json. Only a read-only preview exists until the skin is taken over.
        case generated
        /// The project's own skins/ folder is built as it is.
        case handWritten
    }

    private var fm: FileManager { .default }

    var skinsFolder: URL { root.appending(path: "skins") }
    var uiJSON: URL { root.appending(path: "ui.json") }
    var hasPluginManifest: Bool { fm.fileExists(atPath: root.appending(path: "plugin.json").path) }
    var hasUIJSON: Bool { fm.fileExists(atPath: uiJSON.path) }
    var hasHandWrittenSkin: Bool { fm.fileExists(atPath: skinsFolder.appending(path: "TUI.json").path) }

    var uiSource: UISource {
        if hasHandWrittenSkin { return .handWritten }
        if hasUIJSON || generatedSkinFolder != nil { return .generated }
        return .none
    }

    /// The "<Manufacturer> - VST - <Name>" folder the last build produced.
    var outputFolder: URL? {
        let build = root.appending(path: "build")
        let items = (try? fm.contentsOfDirectory(at: build, includingPropertiesForKeys: nil)) ?? []
        return items.sorted { $0.lastPathComponent < $1.lastPathComponent }.first { $0.lastPathComponent.contains(" - VST - ") }
    }

    /// The skin the last build generated from ui.json (inside the build output).
    var generatedSkinFolder: URL? {
        guard let output = outputFolder else { return nil }
        let folder = output.appending(path: "Plugin Skins")
        return fm.fileExists(atPath: folder.appending(path: "TUI.json").path) ? folder : nil
    }

    // MARK: Finding the project from any folder inside it

    /// A plugin project folder from the folder the user picked. Picking the build output (or a
    /// folder inside it) gives the project the output was built from, so there is only ever one
    /// project to open, edit, build and deploy.
    static func resolveRoot(_ picked: URL) -> URL {
        let parts = picked.standardizedFileURL.pathComponents
        guard let buildIndex = parts.lastIndex(of: "build"), buildIndex > 0 else { return picked }
        let candidate = URL(fileURLWithPath: NSString.path(withComponents: Array(parts[..<buildIndex])))
        let project = PluginProject(root: candidate)
        return project.hasPluginManifest && (project.hasUIJSON || FileManager.default.fileExists(atPath: candidate.appending(path: "build").path))
            ? candidate : picked
    }

    // MARK: Switching how the UI is made

    enum ProjectError: LocalizedError {
        case alreadyHandWritten, noGeneratedSkin, notHandWritten

        var errorDescription: String? {
            switch self {
            case .alreadyHandWritten: "This project already has its own skins/ folder."
            case .noGeneratedSkin: "There is no generated UI yet. Build the project once first."
            case .notHandWritten: "This project has no skins/ folder to put away."
            }
        }
    }

    /// Copy the generated UI into <project>/skins/ so it can be edited and is built from then on.
    /// ui.json stays where it is but the build ignores it while skins/ exists.
    func takeOverGeneratedSkin() throws {
        guard !hasHandWrittenSkin else { throw ProjectError.alreadyHandWritten }
        guard let generated = generatedSkinFolder else { throw ProjectError.noGeneratedSkin }
        // An empty or half-made skins/ would stop the copy, so move it aside first.
        if fm.fileExists(atPath: skinsFolder.path) { try setAside(skinsFolder) }
        try fm.copyItem(at: generated, to: skinsFolder)
    }

    /// Put skins/ away (renamed) so the next build generates the UI from ui.json again. That build moves it to the Trash (SkinCleanup).
    @discardableResult
    func returnToGeneratedUI() throws -> URL {
        guard fm.fileExists(atPath: skinsFolder.path) else { throw ProjectError.notHandWritten }
        return try setAside(skinsFolder)
    }

    @discardableResult
    private func setAside(_ folder: URL) throws -> URL {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        var target = root.appending(path: "skins.off-\(stamp)")
        var n = 2
        while fm.fileExists(atPath: target.path) { target = root.appending(path: "skins.off-\(stamp)-\(n)"); n += 1 }
        try fm.moveItem(at: folder, to: target)
        return target
    }
}
