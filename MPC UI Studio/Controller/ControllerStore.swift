//
//  ControllerStore.swift
//  MPC UI Studio
//
//  Controller projects live in their own folder, next to the plugin projects
//  and never inside the SDKs:
//
//      <root>/<scriptName>/controller.json   the project (what the editor edits)
//      <root>/<scriptName>/<scriptName>.ini  generated, kept in step on every save
//      <root>/<scriptName>/<scriptName>.lua
//
//  The folder is also exactly what goes into an MPC `Devices` folder.
//

import Foundation

nonisolated struct ControllerStore: Sendable {
    static let projectFileName = "controller.json"

    var root: URL

    /// `…/mpc-controllers` beside the plugin projects folder.
    static func defaultRoot(projects: URL) -> URL {
        projects.deletingLastPathComponent().appendingPathComponent("mpc-controllers", isDirectory: true)
    }

    func folder(for project: ControllerProject) -> URL {
        root.appendingPathComponent(project.scriptName, isDirectory: true)
    }

    /// Controller folders (those holding a controller.json), by name.
    func list() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return items
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent(Self.projectFileName).path) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    func load(_ folder: URL) throws -> ControllerProject {
        let data = try Data(contentsOf: folder.appendingPathComponent(Self.projectFileName))
        return try JSONDecoder().decode(ControllerProject.self, from: data)
    }

    struct SaveResult: Sendable {
        var folder: URL
        /// False when the project has errors, so the old .ini/.lua were left as they were.
        var wroteScript: Bool
    }

    /// Writes controller.json, and the generated pair when the project has no errors.
    @discardableResult
    func save(_ project: ControllerProject) throws -> SaveResult {
        guard ControllerGenerator.isValidScriptName(project.scriptName) else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: "“\(project.scriptName)” is not a valid script name: start with a lower-case letter and use letters, digits and underscores."])
        }
        let folder = folder(for: project)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(project).write(to: folder.appendingPathComponent(Self.projectFileName), options: .atomic)

        let generated = ControllerGenerator.generate(project)
        guard !generated.hasErrors else { return SaveResult(folder: folder, wroteScript: false) }
        try generated.ini.write(to: folder.appendingPathComponent(generated.iniFileName), atomically: true, encoding: .utf8)
        try generated.lua.write(to: folder.appendingPathComponent(generated.luaFileName), atomically: true, encoding: .utf8)
        return SaveResult(folder: folder, wroteScript: true)
    }

    /// The desktop MPC software's user `Devices` folder on this Mac.
    static var desktopDevicesFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Akai/MPC 3/Devices", isDirectory: true)
    }

    /// Copies the generated pair into `<devices>/<scriptName>/`. Other scripts in `devices` are left alone.
    @discardableResult
    static func install(_ generated: GeneratedController, into devices: URL) throws -> URL {
        let folder = devices.appendingPathComponent(generated.scriptName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try generated.ini.write(to: folder.appendingPathComponent(generated.iniFileName), atomically: true, encoding: .utf8)
        try generated.lua.write(to: folder.appendingPathComponent(generated.luaFileName), atomically: true, encoding: .utf8)
        return folder
    }
}
