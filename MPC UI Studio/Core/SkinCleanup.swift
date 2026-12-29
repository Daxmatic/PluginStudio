//
//  SkinCleanup.swift
//  MPC UI Studio
//
//  Before a build, old skin material is moved to the Trash so it doesn't travel to the MPC:
//    • pictures in skins/ that no skin file refers to (artwork of an earlier style, pictures replaced
//      by Fix all, widgets that were deleted), and
//    • skin folders put aside by "Customize as skin" or "Use ui.json again" (skins.off-<date>).
//  The SDK build copies skins/ to Plugin Skins/ file for file, so whatever is left in skins/ is installed.
//
//  Kept, always: browser_images/ (the MPC reads soundsmode and trackedit by name), every file that is
//  not a picture, and every picture named in a skin file (TUI.json, Q-Links.json, desktop layouts) or
//  in `alsoUsed` (the open skin with its undo history, so ⌘Z still finds its pictures).
//  Names are compared without regard to case, so a picture is never removed over a case mismatch.
//

import Foundation

nonisolated enum SkinCleanup {

    static let pictureExtensions: Set<String> = ["png", "jpg", "jpeg"]
    static let setAsidePrefix = "skins.off-"

    struct Plan: Equatable, Sendable {
        var unusedPictures: [URL] = []
        var setAsideFolders: [URL] = []
        var isEmpty: Bool { unusedPictures.isEmpty && setAsideFolders.isEmpty }
    }

    struct Report: Equatable, Sendable {
        var pictures = 0
        var folders = 0
        var bytes: Int64 = 0
        var failures: [String] = []

        var summary: String {
            var parts: [String] = []
            if pictures > 0 { parts.append("\(pictures) unused picture\(pictures == 1 ? "" : "s")") }
            if folders > 0 { parts.append("\(folders) old skin folder\(folders == 1 ? "" : "s")") }
            guard !parts.isEmpty else { return "Skins are clean: nothing unused." }
            let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return "Moved \(parts.joined(separator: " and ")) to the Trash (\(size))."
        }
    }

    // MARK: Plan

    /// What a cleanup of `project` would move to the Trash. `alsoUsed` are extra skin trees whose pictures stay.
    static func plan(project: URL, alsoUsed: [JSON] = []) -> Plan {
        let fm = FileManager.default
        var plan = Plan()
        let top = (try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? []
        plan.setAsideFolders = top.filter {
            $0.lastPathComponent.hasPrefix(setAsidePrefix) && isRealDirectory($0)
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }

        let skins = project.appending(path: "skins", directoryHint: .isDirectory)
        guard isRealDirectory(skins) else { return plan }
        var used = Set<String>()
        var skinFiles = 0
        for file in files(in: skins) where file.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: file), let tree = try? JSONParser.parse(data) else {
                // A skin file that can't be read might name any picture: leave everything alone.
                return Plan(setAsideFolders: plan.setAsideFolders)
            }
            collect(tree, into: &used)
            skinFiles += 1
        }
        // Without any skin file there is nothing to measure "unused" against.
        guard skinFiles > 0 else { return plan }
        for tree in alsoUsed { collect(tree, into: &used) }

        plan.unusedPictures = files(in: skins).filter { file in
            guard pictureExtensions.contains(file.pathExtension.lowercased()) else { return false }
            let path = relativePath(of: file, in: skins)
            if path.lowercased().hasPrefix("browser_images/") { return false }
            return !used.contains(path.lowercased())
        }
        return plan
    }

    /// Every string in the tree, normalised like a picture path ("./a/b.png" → "a/b.png", lower case).
    static func collect(_ tree: JSON, into used: inout Set<String>) {
        switch tree {
        case .string(let text):
            var path = text.replacingOccurrences(of: "\\", with: "/")
            while path.hasPrefix("./") { path.removeFirst(2) }
            while path.hasPrefix("/") { path.removeFirst() }
            used.insert(path.lowercased())
        case .array(let items):
            for item in items { collect(item, into: &used) }
        case .object(let object):
            for member in object.members { collect(member.value, into: &used) }
        case .null, .bool, .number:
            break
        }
    }

    // MARK: Clean

    /// Move everything in the plan to the Trash (tests pass a plain delete), then drop folders in skins/ that were left empty.
    static func perform(_ plan: Plan, project: URL,
                        remove: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Report {
        let fm = FileManager.default
        var report = Report()
        for file in plan.unusedPictures {
            let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            do {
                try remove(file)
                report.pictures += 1
                report.bytes += size
            } catch {
                report.failures.append("\(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
        for folder in plan.setAsideFolders {
            let size = files(in: folder).reduce(Int64(0)) {
                $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            do {
                try remove(folder)
                report.folders += 1
                report.bytes += size
            } catch {
                report.failures.append("\(folder.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !plan.unusedPictures.isEmpty { removeEmptyFolders(in: project.appending(path: "skins", directoryHint: .isDirectory)) }
        return report
    }

    // MARK: Files

    /// Regular files below `folder`, without following links. Hidden files are skipped.
    private static func files(in folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles]) else { return [] }
        var found: [URL] = []
        while let item = walker.nextObject() as? URL {
            let values = try? item.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true, values?.isSymbolicLink != true { found.append(item) }
        }
        return found.sorted { $0.path < $1.path }
    }

    private static func relativePath(of file: URL, in folder: URL) -> String {
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let parts = file.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return parts.dropFirst(base.count).joined(separator: "/")
    }

    private static func isRealDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }

    /// Remove sub-folders of `folder` that hold nothing any more (deepest first). `folder` itself stays.
    private static func removeEmptyFolders(in folder: URL) {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        var folders: [URL] = []
        while let item = walker.nextObject() as? URL {
            if isRealDirectory(item) { folders.append(item) }
        }
        for sub in folders.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            let left = (try? fm.contentsOfDirectory(atPath: sub.path))?.filter { $0 != ".DS_Store" } ?? ["?"]
            if left.isEmpty { try? fm.removeItem(at: sub) }
        }
    }
}
