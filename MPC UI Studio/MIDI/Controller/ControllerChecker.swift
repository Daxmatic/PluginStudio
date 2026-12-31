//
//  ControllerChecker.swift
//  MPC UI Studio
//
//  Runs the MPC SDK's own check_controller_script.py (--strict) on a generated
//  .ini + .lua pair and parses what it prints. The checker applies MPC's .ini
//  acceptance rules, runs `luac -p` when available and lints the Lua against
//  the API reference, so the generator is not trusted to mark its own work.
//

import Foundation

nonisolated struct ControllerCheckResult: Sendable, Equatable {
    var errors: [String] = []
    var warnings: [String] = []
    var notes: [String] = []
    /// Set when the checker could not be run at all (no SDK, no Python…).
    var failure: String?

    var ran: Bool { failure == nil }
    var passed: Bool { ran && errors.isEmpty && warnings.isEmpty }
}

nonisolated enum ControllerChecker {

    static func scriptURL(sdk: URL) -> URL {
        sdk.appendingPathComponent("features/code/midi-controller-scripts/skills/write-mpc-controller-script/check_controller_script.py")
    }

    /// Splits the checker's output into ERROR / WARNING / NOTE lines.
    /// A `luac` that isn't Lua 5.4 is a fact about this Mac, not about the script, so it is a note.
    static func parse(_ output: String) -> ControllerCheckResult {
        var result = ControllerCheckResult()
        for raw in output.split(separator: "\n") {
            let line = String(raw)
            if line.hasPrefix("ERROR: ") { result.errors.append(String(line.dropFirst(7))) }
            else if line.hasPrefix("WARNING: ") {
                let text = String(line.dropFirst(9))
                if text.contains("not Lua 5.4") { result.notes.append(text) } else { result.warnings.append(text) }
            }
            else if line.hasPrefix("NOTE: ") { result.notes.append(String(line.dropFirst(6))) }
        }
        return result
    }

    /// Writes the pair to a temporary folder and checks it. Nothing is installed.
    static func check(_ files: GeneratedController, sdk: URL, python: String) async -> ControllerCheckResult {
        let script = scriptURL(sdk: sdk)
        guard FileManager.default.fileExists(atPath: script.path) else {
            return ControllerCheckResult(failure: "The MPC SDK checker was not found at \(script.path). Set the MPC SDK folder in Setup.")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("controller-check-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try files.ini.write(to: folder.appendingPathComponent(files.iniFileName), atomically: true, encoding: .utf8)
            try files.lua.write(to: folder.appendingPathComponent(files.luaFileName), atomically: true, encoding: .utf8)
        } catch {
            return ControllerCheckResult(failure: "Could not write the files to check: \(error.localizedDescription)")
        }

        let result = await ProcessRunner.run(
            executable: python.isEmpty ? "/usr/bin/python3" : python,
            arguments: ["-I", script.path, "--strict", folder.appendingPathComponent(files.iniFileName).path])
        var parsed = parse(result.output)
        // A non-zero exit with nothing parsed means the tool itself failed, not the script. (--strict also exits 1
        // for the luac-version warning that `parse` files as a note, so exit status alone says nothing.)
        if result.status != 0, parsed.errors.isEmpty, parsed.warnings.isEmpty, parsed.notes.isEmpty {
            parsed.failure = "The checker did not run: " + (result.combined.isEmpty ? "exit \(result.status)" : result.combined)
        }
        return parsed
    }
}
