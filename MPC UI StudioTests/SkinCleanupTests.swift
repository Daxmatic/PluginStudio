//
//  SkinCleanupTests.swift
//  MPC UI StudioTests
//
//  What the pre-build cleanup moves to the Trash, and what it must keep.
//  Temp projects only; `perform` deletes instead of using the Trash, so tests leave nothing behind.
//

import Foundation
import Testing
@testable import MPC_UI_Studio

@Suite("Skin cleanup")
struct SkinCleanupTests {

    @Test("Pictures no skin file names are unused; named ones, browser_images and other files stay")
    func findsUnusedPictures() throws {
        let project = try Self.project(files: [
            "skins/TUI.json": #"{"a": {"image": "knob.png"}, "b": ["studio/styles/neon/seg.png"], "c": "./Studio/Field.PNG"}"#,
            "skins/Q-Links.json": #"{"icon": "qlink.png"}"#,
            "skins/knob.png": "", "skins/qlink.png": "", "skins/studio/styles/neon/seg.png": "",
            "skins/studio/field.png": "",                 // named with other case and ./: kept
            "skins/old-knob.png": "", "skins/studio/mine/1234/hit_area.png": "",
            "skins/browser_images/soundsmode.png": "", "skins/browser_images/extra.png": "",
            "skins/TUI.json.orig": "", "skins/font.ttf": ""
        ])
        defer { try? FileManager.default.removeItem(at: project) }

        let plan = SkinCleanup.plan(project: project)
        #expect(Self.names(plan.unusedPictures, in: project) == ["skins/old-knob.png", "skins/studio/mine/1234/hit_area.png"])
        #expect(plan.setAsideFolders.isEmpty)
    }

    @Test("Pictures still named by the open skin or its undo history are kept")
    func keepsWhatTheOpenSkinUses() throws {
        let project = try Self.project(files: [
            "skins/TUI.json": #"{"image": "new.png"}"#,
            "skins/new.png": "", "skins/old.png": ""
        ])
        defer { try? FileManager.default.removeItem(at: project) }
        let history = try JSONParser.parse(#"{"image": "old.png"}"#)

        #expect(SkinCleanup.plan(project: project, alsoUsed: [history]).unusedPictures.isEmpty)
        #expect(Self.names(SkinCleanup.plan(project: project).unusedPictures, in: project) == ["skins/old.png"])
    }

    @Test("Set-aside skin folders are found; the skins folder itself is not")
    func findsSetAsideFolders() throws {
        let project = try Self.project(files: [
            "skins/TUI.json": "{}",
            "skins.off-2026-12-27T08-12-19Z/TUI.json": "{}",
            "skins.off-2026-12-27T08-17-59Z/TUI.json": "{}",
            "skins-notes.txt": ""
        ])
        defer { try? FileManager.default.removeItem(at: project) }

        let plan = SkinCleanup.plan(project: project)
        #expect(plan.setAsideFolders.map(\.lastPathComponent) == ["skins.off-2026-12-27T08-12-19Z", "skins.off-2026-12-27T08-17-59Z"])
    }

    @Test("An unreadable skin file, or no skin file at all, leaves every picture alone")
    func unreadableSkinKeepsEverything() throws {
        let broken = try Self.project(files: ["skins/TUI.json": "{ not json", "skins/a.png": ""])
        let empty = try Self.project(files: ["skins/a.png": ""])
        defer { try? FileManager.default.removeItem(at: broken); try? FileManager.default.removeItem(at: empty) }

        #expect(SkinCleanup.plan(project: broken).unusedPictures.isEmpty)
        #expect(SkinCleanup.plan(project: empty).unusedPictures.isEmpty)
    }

    @Test("Cleaning moves the files away and removes folders it left empty")
    func performCleans() throws {
        let project = try Self.project(files: [
            "skins/TUI.json": #"{"image": "keep.png"}"#,
            "skins/keep.png": "", "skins/studio/mine/1234/old.png": "",
            "skins.off-2026-12-27T08-12-19Z/TUI.json": "{}"
        ])
        defer { try? FileManager.default.removeItem(at: project) }
        let fm = FileManager.default

        let report = SkinCleanup.perform(SkinCleanup.plan(project: project), project: project) { try fm.removeItem(at: $0) }
        #expect(report.pictures == 1 && report.folders == 1 && report.failures.isEmpty)
        #expect(fm.fileExists(atPath: project.appending(path: "skins/keep.png").path))
        #expect(!fm.fileExists(atPath: project.appending(path: "skins/studio").path))
        #expect(!fm.fileExists(atPath: project.appending(path: "skins.off-2026-12-27T08-12-19Z").path))
        #expect(SkinCleanup.plan(project: project).isEmpty)
    }

    // MARK: Fixtures

    static func project(files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "skin-cleanup-\(UUID().uuidString)")
        for (path, text) in files {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return root
    }

    static func names(_ urls: [URL], in project: URL) -> [String] {
        let base = project.resolvingSymlinksInPath().path + "/"
        return urls.map { $0.resolvingSymlinksInPath().path.replacingOccurrences(of: base, with: "") }.sorted()
    }
}
