//
//  BrowserImages.swift
//  MPC UI Studio
//
//  An instrument ships two pictures in browser_images/: the Sounds mode tile (270 x 110) and the Track Edit
//  icon (64 x 64). The SDK's make_tile.py draws them. Plugin Studio makes them when a build finds them missing
//  and remakes them when a style is applied, from that style's tile.png, so they match the UI. Pictures the
//  user made themselves are never overwritten: only ones Plugin Studio drew (marked by a small file) are remade.
//

import Foundation

nonisolated enum BrowserImages {

    private static let marker = ".made-by-plugin-studio"

    /// Make or remake the pictures. `style` (with a tile.png) gives them the style's look; without one the SDK's
    /// default look is used. Returns log lines for the build output.
    static func make(project: URL, style: LibraryStyle?, tc: ToolchainConfig, remake: Bool) async -> [String] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: project.appending(path: "plugin.json").path), isInstrument(project) else { return [] }
        let folder = project.appending(path: "browser_images")
        let tile = ["png", "jpg"].map { folder.appending(path: "soundsmode.\($0)") }.first { fm.fileExists(atPath: $0.path) }
        let icon = ["png", "jpg"].map { folder.appending(path: "trackedit.\($0)") }.first { fm.fileExists(atPath: $0.path) }
        let ours = fm.fileExists(atPath: folder.appending(path: marker).path)
        // Missing: always make. Present: only remake what Plugin Studio drew itself.
        if tile != nil, icon != nil, !(remake && ours) { return [] }

        let script = tc.builderSDKURL.appending(path: "tools/make_tile.py")
        guard !tc.pythonPath.isEmpty, fm.fileExists(atPath: script.path) else {
            return ["Plugin Studio: no Sounds tile or Track Edit icon, and make_tile.py was not found."]
        }
        // make_tile.py writes both files: keep the one the user made if only the other is missing.
        let keep = ours ? [] : [tile, icon].compactMap { $0 }.compactMap { url in (try? Data(contentsOf: url)).map { (url, $0) } }
        var arguments = ["-I", script.path, project.path]
        let art = style?.folder.appending(path: "tile.png")
        if let style, let art, fm.fileExists(atPath: art.path) {
            arguments += ["--background", art.path, "--accent", "ff" + (style.focusColour ?? style.heading)]
        }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let result = await ProcessRunner.run(executable: tc.pythonPath, arguments: arguments, directory: tc.builderSDKURL,
                                             environment: tc.childEnvironment)
        for (url, data) in keep { try? data.write(to: url, options: .atomic) }
        guard result.ok else { return ["Plugin Studio: make_tile.py failed: \(result.combined)"] }
        if keep.isEmpty { try? Data().write(to: folder.appending(path: marker)) }
        return ["Plugin Studio: made the Sounds mode tile and Track Edit icon (browser_images/)\(style.map { " in the \($0.title) style" } ?? "")."]
    }

    /// Effects have no Sounds tile.
    private static func isInstrument(_ project: URL) -> Bool {
        guard let data = try? Data(contentsOf: project.appending(path: "plugin.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = json["kind"] as? String else { return true }
        return !kind.lowercased().contains("effect")
    }
}
