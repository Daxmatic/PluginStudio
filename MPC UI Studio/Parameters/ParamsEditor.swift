//
//  ParamsEditor.swift
//  MPC UI Studio
//
//  State for the Studio's Params panel: the plugin's parameters as the last build described them
//  (build/params.full.json), their declarations in the C++ source, and the checks. Edits go to the
//  source; building regenerates the data.
//

import Foundation
import Observation

@Observable
@MainActor
final class ParamsEditor {
    private(set) var root: URL?
    private(set) var table = ParameterTable()
    private(set) var declarations: [ParamSource.Declaration] = []
    private(set) var issues: [ParamIssue] = []
    var message: String?
    var errorMessage: String?

    var hasData: Bool { !table.isEmpty }

    /// Read the project's parameter data and source declarations.
    func load(project: URL?) {
        root = project
        reload()
    }

    func reload() {
        message = nil; errorMessage = nil
        guard let root else { table = ParameterTable(); declarations = []; issues = []; return }
        table = ParameterTable.discover(near: root)
        declarations = ParamSource.declarations(in: root)
        var found = ParamsChecker.lintProject(root)
        if let source = table.source, source.lastPathComponent == "params.full.json",
           let data = try? Data(contentsOf: source), let json = try? JSONParser.parse(data) {
            found += ParamsChecker.checkData(json)
        }
        issues = found
    }

    /// The source declaration of `p`, when its id is a literal declared exactly once.
    func declaration(for p: PluginParameter) -> ParamSource.Declaration? {
        guard let id = p.stringID else { return nil }
        let matches = declarations.filter { $0.paramID == id }
        return matches.count == 1 ? matches[0] : nil
    }

    func issues(for p: PluginParameter) -> [ParamIssue] {
        issues.filter { issue in
            issue.message.contains("parameter \(p.index) ") || issue.message.contains("“\(p.name)”")
                || (p.stringID.map { issue.message.contains("(\"\($0)\")") } ?? false)
        }
    }

    /// The parameter an issue is about (by its number, name or id), so the panel can jump to it.
    func parameter(for issue: ParamIssue) -> PluginParameter? {
        table.parameters.first { issues(for: $0).contains(issue) }
    }

    /// Whether the issue is one the panel can repair by itself: a numeric declaration with no unit argument.
    func canAutoFix(_ issue: ParamIssue) -> Bool {
        guard issue.message.contains("has no unit"), let p = parameter(for: issue), let d = declaration(for: p) else { return false }
        return d.kind.isNumeric && d.args.count == 5
    }

    /// Add an explicit empty unit to the declaration the issue is about.
    func autoFix(_ issue: ParamIssue) {
        guard canAutoFix(issue), let p = parameter(for: issue), let d = declaration(for: p) else { return }
        var fields = ParamSource.fields(of: d)
        fields.unit = ""
        save(fields, to: d)
        message = "Added an empty unit to “\(p.name)”. Set a real unit if one applies."
    }

    func save(_ fields: ParamSource.Fields, to declaration: ParamSource.Declaration) {
        do {
            try ParamSource.save(fields, to: declaration)
            reload()
            message = "Saved to \(declaration.file.lastPathComponent). Build to refresh the plugin and the Studio's parameter data."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addMissingUnits() {
        guard let root else { return }
        let n = ParamsChecker.addMissingUnits(in: root)
        reload()
        message = n == 0 ? "Every parameter already has a unit." : "Added an empty unit to \(n) parameter\(n == 1 ? "" : "s"). Set real units where they apply."
    }
}
