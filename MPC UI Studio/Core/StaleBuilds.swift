//
//  StaleBuilds.swift
//  MPC UI Studio
//
//  Building for one kind of MPC (64-bit only, say) leaves the other kind's library from an earlier build in the
//  output folder, with the parameters it had then. Installed on that kind of MPC, it would load a plugin that no
//  longer matches its skin. The SDK already removes desktop builds that were not made again; this does the same
//  for the MPC builds: the library goes, and so does its line in the output plugin.json.
//

import Foundation

nonisolated enum StaleBuilds {

    /// The plugin.json keys of the MPC libraries, with the file name ending the SDK gives each.
    static let mpcKeys = ["file32", "file64"]

    /// Remove the MPC libraries other than `kept` ("file32" or "file64") from `output`. Returns the files removed.
    @discardableResult
    static func removeMPCBuilds(otherThan kept: String, in output: URL) -> [String] {
        let manifestURL = output.appending(path: "plugin.json")
        guard let data = try? Data(contentsOf: manifestURL), var manifest = try? JSONParser.parse(data) else { return [] }
        var removed: [String] = []
        for key in mpcKeys where key != kept {
            guard let relative = manifest[key]?.stringValue else { continue }
            let file = output.appending(path: relative)
            if FileManager.default.fileExists(atPath: file.path) {
                try? FileManager.default.removeItem(at: file)
                removed.append(relative)
            }
            manifest.removeValue(at: [.key(key)])
        }
        if manifest != (try? JSONParser.parse(data)) {
            try? Data(JSONWriter.string(manifest, indent: "  ", trailingNewline: true).utf8).write(to: manifestURL, options: .atomic)
        }
        return removed
    }

    /// True when the validator's only errors are about the kind of MPC not built this time: its plugin.json key is
    /// missing (validate.py wants both; the installer wants no key for a library that isn't there), or the key is
    /// there but its library is not (build.py copies the project's plugin.json, which lists both, before the
    /// cleanup has run). The build's closing "ERROR: validate.py reported problems" line is not one of its own.
    static func onlyUnbuiltKindMissing(in log: [String], unbuilt key: String) -> Bool {
        let errors = log.filter { $0.hasPrefix("ERROR") && !$0.hasPrefix("ERROR:") }
        return !errors.isEmpty && errors.allSatisfy { line in
            line == "ERROR  plugin.json is missing required keys: \(key)"
                || (line.hasPrefix("ERROR  plugin.json \"\(key)\" = ") && line.hasSuffix("does not exist in the plugin folder"))
        }
    }
}
