//
//  AppModel+StyleInstall.swift
//  MPC UI Studio
//
//  Library > Styles without Terminal: download the latest style pack, install one from a file,
//  or open the folder the styles live in.
//

import AppKit
import Foundation

extension AppModel {

    /// Download the latest style pack from the Plugin Studio Styles releases and install it.
    func downloadLatestStyles() async -> StyleInstaller.Result? {
        do {
            let zip = try await StyleInstaller.downloadLatest()
            defer { try? FileManager.default.removeItem(at: zip) }
            return await installStyles(from: zip)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Install a style pack from a .zip or a folder, then show the new styles and widgets.
    func installStyles(from source: URL) async -> StyleInstaller.Result? {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        do {
            let result = try await StyleInstaller.install(from: source, into: AppSupport.directory)
            styles.reload()
            components.reload()
            ensureStyleComboboxes()
            lastError = nil
            statusMessage = result.summary
            return result
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Show the styles folder in Finder, making it first if no style was installed yet.
    func showStylesInFinder() {
        let folder = AppSupport.directory.appending(path: "Styles", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}
