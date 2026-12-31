//
//  AppModel+Recent.swift
//  MPC UI Studio
//
//  Remembering which projects were opened, for Open Recent and the Studio's start page.
//

import Foundation

extension AppModel {

    /// The five projects to offer: the ones opened last, topped up with the most recently changed plugin folders.
    var recentProjects: [URL] {
        let fm = FileManager.default
        // Only real projects top the list up: a plugin project, or a folder with a skin or a ui.json.
        let byDate = listProjects().filter(isProjectFolder).map { url in
            (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        .sorted { $0.1 > $1.1 }.map(\.0)
        return RecentProjects.list(recent: recentPaths, candidates: byDate) { fm.fileExists(atPath: $0) }
    }

    func noteRecent(_ url: URL) {
        guard RecentProjects.isRememberable(url.path) else { return }
        recentPaths = RecentProjects.adding(url.standardizedFileURL.path, to: recentPaths)
        UserDefaults.standard.set(recentPaths, forKey: RecentProjects.defaultsKey)
    }

    /// A folder the Studio can open: a plugin project, or one with a ui.json or a skin of its own.
    private func isProjectFolder(_ url: URL) -> Bool {
        let project = PluginProject(root: url)
        let fm = FileManager.default
        return project.hasPluginManifest || project.hasUIJSON || project.hasHandWrittenSkin
            || fm.fileExists(atPath: url.appending(path: "TUI.json").path)
            || fm.fileExists(atPath: url.appending(path: "Plugin Skins/TUI.json").path)
    }
}
