//
//  ParamsPanel.swift
//  MPC UI Studio
//
//  The Params page: every parameter of the open plugin with its type, unit, range and choices,
//  the checks the SDK needs, and editing that writes back to the C++ source.
//

import AppKit
import SwiftUI

struct ParamsPanel: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let playState: PlayState
    @Binding var playing: Bool
    @State private var editor = ParamsEditor()
    @State private var search = ""
    @State private var selected: Int?
    @State private var scrollTarget: Int?
    /// How many widgets read each parameter, across every page. Counted when the skin changes, not on every redraw.
    @State private var usage: [Int: Int] = [:]

    private var rows: [PluginParameter] {
        let all = editor.table.parameters
        guard !search.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(search) || ($0.stringID ?? "").localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if editor.root == nil {
                ContentUnavailableView("No plugin project", systemImage: "slider.horizontal.3",
                                       description: Text("Open a plugin project to see and edit its parameters."))
            } else if !editor.hasData {
                ContentUnavailableView("No parameter data yet", systemImage: "slider.horizontal.3",
                                       description: Text("Build the plugin once: the build writes params.full.json with every parameter."))
            } else {
                list
            }
        }
        .task(id: model.projectURL) { editor.load(project: model.pluginProject?.root) }
        .task(id: "\(ObjectIdentifier(skin))-\(skin.revision)") { usage = Self.usage(in: skin) }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Parameters").font(.headline)
                Text("\(editor.table.parameters.count)").foregroundStyle(.secondary)
                Spacer()
                Button { loadProject() } label: { Label("Load plugin…", systemImage: "folder") }
                    .labelStyle(.iconOnly)
                    .help("Load the parameters of another plugin project")
                Button { editor.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                    .labelStyle(.iconOnly)
                    .help("Read the build data and the source again")
                Button { exportFromLayout() } label: { Label("Export from layout", systemImage: "square.and.arrow.up") }
                    .labelStyle(.iconOnly)
                    .disabled(model.projectURL == nil)
                    .help("Write params-export.json: a rough parameter list guessed from the widgets of this skin")
            }
            TextField("Search name or id", text: $search).textFieldStyle(.roundedBorder)
            let errors = editor.issues.filter { $0.severity == .error }
            if !editor.issues.isEmpty {
                DisclosureGroup {
                    // Bounded and lazy: a plugin can have hundreds of notes, which must not grow the header.
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(editor.issues) { issue in
                                issueRow(issue)
                            }
                        }
                    }
                    .frame(maxHeight: 160)
                } label: {
                    Label("\(errors.count) error\(errors.count == 1 ? "" : "s"), \(editor.issues.count - errors.count) other",
                          systemImage: errors.isEmpty ? "info.circle" : "exclamationmark.triangle.fill")
                        .foregroundStyle(errors.isEmpty ? Color.secondary : Color.red)
                        .font(.caption)
                }
                if editor.issues.contains(where: { $0.message.contains("has no unit argument") }) {
                    Button("Add missing units") { editor.addMissingUnits() }
                        .controlSize(.small)
                        .help("Add an explicit empty unit \"\" to every parameter declared without one")
                }
            }
            if let message = editor.message { Text(message).font(.caption).foregroundStyle(.green) }
            if let error = editor.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(12)
    }

    /// One issue: click to jump to its parameter; fixable ones also get a Fix button.
    private func issueRow(_ issue: ParamIssue) -> some View {
        let target = editor.parameter(for: issue)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Button {
                if let target { jump(to: target) }
            } label: {
                Text(issue.line)
                    .font(.caption2).foregroundStyle(issue.severity == .error ? .red : .secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(target == nil)
            .help(target == nil ? "This issue is not about one parameter" : "Show this parameter")
            if editor.canAutoFix(issue) {
                Button("Fix") { editor.autoFix(issue) }
                    .controlSize(.mini)
                    .help("Add an explicit empty unit to this parameter")
            }
        }
    }

    private func jump(to p: PluginParameter) {
        search = ""
        selected = p.index
        scrollTarget = p.index
    }

    private func exportFromLayout() {
        guard let root = model.projectURL else { return }
        do {
            let url = try ParamsExport.write(from: skin, to: root)
            editor.message = "Wrote \(url.lastPathComponent) with the parameters the layout uses"
            editor.errorMessage = nil
        } catch {
            editor.errorMessage = error.localizedDescription
        }
    }

    private func loadProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose a plugin project folder to load its parameters"
        if panel.runModal() == .OK, let url = panel.url {
            selected = nil
            editor.load(project: url)
        }
    }

    // MARK: List

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { p in
                        ParamRow(parameter: p, used: usage[p.index] ?? 0, hasIssues: !editor.issues(for: p).isEmpty,
                                 editor: editor, skin: skin, playState: playState, selected: $selected, playing: $playing)
                            .id(p.index)
                        Divider()
                    }
                }
            }
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                withAnimation { proxy.scrollTo(target, anchor: .top) }
                scrollTarget = nil
            }
        }
    }

    private static func usage(in skin: SkinDocument) -> [Int: Int] {
        var counts: [Int: Int] = [:]
        for tab in skin.tabs {
            for node in tab.nodes where node.depth == 0 {
                for index in skin.wiredParameters(of: node) { counts[index, default: 0] += 1 }
            }
        }
        return counts
    }
}
