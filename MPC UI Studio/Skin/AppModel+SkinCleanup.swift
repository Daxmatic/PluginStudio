//
//  AppModel+SkinCleanup.swift
//  MPC UI Studio
//
//  Before every build: move unused pictures in skins/ and set-aside skin folders to the Trash.
//

import Foundation

extension AppModel {

    /// Clean up `project` (see SkinCleanup) and return the lines for the build log.
    /// Pictures the open skin still uses, now or in its undo history, are kept.
    func cleanUpSkins(in project: URL) -> [String] {
        let plan = SkinCleanup.plan(project: project, alsoUsed: skin?.treesInHistory ?? [])
        guard !plan.isEmpty else { return ["Skin cleanup: nothing unused in skins/."] }
        let report = SkinCleanup.perform(plan, project: project)
        images.invalidate()
        var lines = ["Skin cleanup: \(report.summary)"]
        lines += plan.setAsideFolders.map { "  Trash: \($0.lastPathComponent)/" }
        lines += plan.unusedPictures.prefix(20).map { "  Trash: skins/\($0.lastPathComponent)" }
        if plan.unusedPictures.count > 20 { lines.append("  … and \(plan.unusedPictures.count - 20) more pictures") }
        lines += report.failures.map { "  Could not move \($0)" }
        return lines
    }
}
