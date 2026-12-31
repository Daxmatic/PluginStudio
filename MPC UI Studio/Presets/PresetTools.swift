//
//  PresetTools.swift
//  MPC UI Studio
//
//  The SDK's own presets.py, run on the open project: its check is the final word on the files, and its
//  import brings in presets a player saved on the MPC (exact values, whatever the parameter curves are).
//

import Foundation

nonisolated enum PresetTools {

    /// True when the plugin's source declares built-in programs (addProgram), which cannot be mixed with preset files.
    static func pluginHasBuiltInPrograms(in project: URL) -> Bool {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: project, includingPropertiesForKeys: [.isRegularFileKey],
                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return false }
        for case let url as URL in walker {
            // The build output holds copies of everything; only the project's own source counts.
            if url.pathComponents.contains("build") { walker.skipDescendants(); continue }
            guard ["cpp", "cc", "h", "hpp"].contains(url.pathExtension.lowercased()),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            if text.contains("addProgram(") { return true }
        }
        return false
    }

    /// `presets.py <verb> <project> [extra]`, in the SDK folder. The output is the tool's own words.
    static func run(_ verb: String, project: URL, extra: [String] = [], tc: ToolchainConfig) async -> ProcessResult {
        await ProcessRunner.run(executable: tc.pythonPath, arguments: ["tools/presets.py", verb, project.path] + extra,
                                directory: tc.builderSDKURL, environment: tc.childEnvironment)
    }
}
