//
//  RecentProjects.swift
//  MPC UI Studio
//
//  The projects opened most recently, for the File menu and the Studio's start page: newest first, at most five.
//  When fewer have been opened, the list is topped up with the projects folder's most recently changed plugins.
//

import Foundation

nonisolated enum RecentProjects {
    static let limit = 5
    static let defaultsKey = "recentProjectPaths"

    /// Whether `path` is worth remembering: not a temporary folder (the tests open those inside the app, and a
    /// folder there is gone after a restart anyway).
    static func isRememberable(_ path: String) -> Bool {
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).standardizedFileURL.resolvingSymlinksInPath().path
        let resolved = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        return !(resolved == temp || resolved.hasPrefix(temp + "/") || resolved.hasPrefix("/private/var/folders/")
                 || resolved.hasPrefix("/var/folders/") || resolved.hasPrefix("/tmp/") || resolved.hasPrefix("/private/tmp/"))
    }

    /// `paths` with `path` moved to the front, without duplicates, cut to `limit`.
    static func adding(_ path: String, to paths: [String]) -> [String] {
        Array(([path] + paths.filter { $0 != path }).prefix(limit))
    }

    /// The recent folders that still exist, then `candidates` (newest first) until there are `limit`.
    static func list(recent: [String], candidates: [URL], exists: (String) -> Bool) -> [URL] {
        var result = recent.filter { isRememberable($0) && exists($0) }.map { URL(fileURLWithPath: $0) }
        let taken = Set(result.map(\.standardizedFileURL.path))
        for url in candidates where result.count < limit && !taken.contains(url.standardizedFileURL.path) {
            result.append(url)
        }
        return Array(result.prefix(limit))
    }
}
