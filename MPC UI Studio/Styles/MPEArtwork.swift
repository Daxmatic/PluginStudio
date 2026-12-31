//
//  MPEArtwork.swift
//  MPC UI Studio
//
//  The SDK's untouched MPE page pictures (mpe_*.png), kept in Application Support. Styles tint
//  their copies from these. The originals beside a skin's TUI.json do not last: once a style has
//  re-pointed the page to its tinted copies, cleanup moves the unused originals to the Trash, and
//  a second style would have nothing to tint from.
//

import Foundation

enum MPEArtwork {

    /// ~/Library/Application Support/Plugin Studio/MPE Originals
    static var folder: URL { AppSupport.directory.appending(path: "MPE Originals") }

    /// The originals folder, rendering it with the SDK's make_ui_kit.py the first time.
    /// Nil when the SDK or Python is not set up (styles then tint from what the skin has).
    static func ensureOriginals(_ toolchain: ToolchainConfig) async -> URL? {
        let folder = folder
        if FileManager.default.fileExists(atPath: folder.appending(path: "mpe_panel.png").path) { return folder }
        let tool = toolchain.builderSDKURL.appending(path: "tools/make_ui_kit.py")
        guard !toolchain.pythonPath.isEmpty, FileManager.default.fileExists(atPath: tool.path) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let result = await ProcessRunner.run(executable: toolchain.pythonPath,
                                             arguments: ["-I", tool.path, "--only", "mpe", "--theme", "mpc-red", "--out", folder.path, "--quiet"],
                                             environment: toolchain.childEnvironment)
        guard result.ok, FileManager.default.fileExists(atPath: folder.appending(path: "mpe_panel.png").path) else { return nil }
        return folder
    }
}
