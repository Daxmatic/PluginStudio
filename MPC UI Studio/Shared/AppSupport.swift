//
//  AppSupport.swift
//  Plugin Studio
//
//  The app's Application Support folder, and the one-time move of data saved under the app's
//  earlier name ("MPC UI Studio", bundle ID com.dax.MPC-UI-Studio).
//

import Foundation

nonisolated enum AppSupport {
    static let folderName = "Plugin Studio"
    static let legacyFolderName = "MPC UI Studio"
    static let legacyBundleID = "com.dax.MPC-UI-Studio"

    /// ~/Library/Application Support/Plugin Studio
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: folderName, directoryHint: .isDirectory)
    }

    /// Moves the old Application Support folder and settings across, once. Never overwrites newer data.
    static func migrateFromLegacyName() {
        let fm = FileManager.default
        let legacy = directory.deletingLastPathComponent().appending(path: legacyFolderName, directoryHint: .isDirectory)
        if fm.fileExists(atPath: legacy.path), !fm.fileExists(atPath: directory.path) {
            try? fm.moveItem(at: legacy, to: directory)
        }

        // Settings: copied once. The legacy values win, because the new bundle ID may hold leftovers
        // from an unrelated earlier app that used the same ID.
        let defaults = UserDefaults.standard
        let flag = "migratedFromMPCUIStudio"
        guard !defaults.bool(forKey: flag), Bundle.main.bundleIdentifier != legacyBundleID else { return }
        for (key, value) in defaults.persistentDomain(forName: legacyBundleID) ?? [:] where !key.hasPrefix("NS") {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: flag)
    }
}
