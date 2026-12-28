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

    /// How many widgets read each parameter, across every page of the open skin.
    private var usage: [Int: Int] {
        var counts: [Int: Int] = [:]
        for tab in skin.tabs {
            for node in tab.nodes where node.depth == 0 {
                for index in skin.wiredParameters(of: node) { counts[index, default: 0] += 1 }
            }
        }
        return counts
    }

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
        let counts = usage
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { p in
                        row(p, used: counts[p.index] ?? 0).id(p.index)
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

    private func row(_ p: PluginParameter, used: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                selected = selected == p.index ? nil : p.index
            } label: {
                HStack(spacing: 8) {
                    Text("\(p.index)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.name).lineLimit(1)
                        Text(summary(p)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Slider(value: Binding(get: { playState.value(for: p.index, params: skin.params) },
                                          set: { playState.set($0, for: p.index); playing = true }), in: 0...1)
                        .controlSize(.mini).frame(width: 70)
                        .help("Preview this parameter on the canvas (turns Play on)")
                    Text(used == 0 ? "unused" : "\(used)×")
                        .font(.caption2).foregroundStyle(used == 0 ? .orange : .secondary)
                        .help(used == 0 ? "No widget is wired to this parameter" : "Widgets wired to this parameter")
                    if !editor.issues(for: p).isEmpty {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                    }
                    Image(systemName: selected == p.index ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if selected == p.index {
                if p.isChoice, !p.choices.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Plugin choices (\(p.choices.count))").font(.caption.weight(.semibold))
                        Text(p.choices.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.top, 8)
                }
                SkinLabelsEditor(skin: skin, parameter: p)
                    .padding(.horizontal, 12).padding(.top, 8)
                ParamEditForm(editor: editor, parameter: p)
                    .padding(12)
                    .background(.background.tertiary)
            }
        }
    }

    private func summary(_ p: PluginParameter) -> String {
        var parts = [p.kind == .unknown ? "?" : p.kind.rawValue]
        if p.isChoice { parts.append("\(p.choices.count) choices") }
        else if let lo = p.minValue, let hi = p.maxValue { parts.append("\(fmt(lo))…\(fmt(hi))") }
        if !p.unit.isEmpty { parts.append(p.unit) }
        if let id = p.stringID { parts.append(id) }
        return parts.joined(separator: " · ")
    }

    private func fmt(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%g", v) }
}

// MARK: - Editing one parameter

private struct ParamEditForm: View {
    let editor: ParamsEditor
    let parameter: PluginParameter
    @State private var draft = ParamSource.Fields()
    @State private var choiceText = ""

    private var declaration: ParamSource.Declaration? { editor.declaration(for: parameter) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let declaration {
                let original = ParamSource.fields(of: declaration)
                Text("\(declaration.kind.rawValue) in \(declaration.file.lastPathComponent):\(declaration.line)")
                    .font(.caption).foregroundStyle(.secondary)
                if original.name != nil { field("Name", binding(\.name)) }
                if original.unit != nil || declaration.kind.isNumeric { field("Unit", binding(\.unit), suggestions: ["", "Hz", "dB", "%", "ms", "s", "st", "cents", "BPM"]) }
                if declaration.kind.isNumeric {
                    HStack {
                        field("Min", binding(\.min)); field("Max", binding(\.max))
                    }
                    HStack {
                        field("Default", binding(\.defaultValue))
                        if original.decimals != nil || declaration.kind == .float { field("Decimals", binding(\.decimals)) }
                    }
                } else if declaration.kind == .choice {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choices (one per line)").font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: $choiceText)
                            .font(.system(.body, design: .monospaced)).frame(height: 90)
                            .scrollContentBackground(.hidden).background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                    }
                    field("Default (index)", binding(\.defaultValue))
                } else {
                    field("Default (true/false)", binding(\.defaultValue))
                }
                HStack {
                    Button("Save to source") { save(declaration) }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .disabled(!changed(declaration))
                        .help("Rewrite this declaration in the C++ file. Everything else in the file stays as it is.")
                    Button("Revert") { load(declaration) }.controlSize(.small)
                        .disabled(!changed(declaration))
                }
                Text("The id “\(parameter.stringID ?? "")” stays as it is. Saved projects refer to it.")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Label("This parameter is declared by code (in a loop or from variables), so it can't be edited here. Change the source, or ask the agent.",
                      systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { if let declaration { load(declaration) } }
    }

    private func binding(_ key: WritableKeyPath<ParamSource.Fields, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: key] ?? "" }, set: { draft[keyPath: key] = $0 })
    }

    private func field(_ title: String, _ text: Binding<String>, suggestions: [String] = []) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            TextField(title, text: text).textFieldStyle(.roundedBorder)
            if !suggestions.isEmpty {
                Menu {
                    ForEach(suggestions, id: \.self) { s in Button(s.isEmpty ? "(none)" : s) { text.wrappedValue = s } }
                } label: { Image(systemName: "chevron.down.circle") }
                .menuStyle(.borderlessButton).fixedSize()
            }
        }
    }

    private func current(_ declaration: ParamSource.Declaration) -> ParamSource.Fields {
        var f = draft
        if declaration.kind == .choice, f.choices != nil {
            f.choices = choiceText.split(separator: "\n", omittingEmptySubsequences: true).map { String($0) }
        }
        return f
    }

    private func changed(_ declaration: ParamSource.Declaration) -> Bool { current(declaration) != ParamSource.fields(of: declaration) }

    private func load(_ declaration: ParamSource.Declaration) {
        draft = ParamSource.fields(of: declaration)
        choiceText = (draft.choices ?? []).joined(separator: "\n")
        if declaration.kind.isNumeric, draft.unit == nil, declaration.args.count == 5 { draft.unit = "" }
    }

    private func save(_ declaration: ParamSource.Declaration) {
        editor.save(current(declaration), to: declaration)
    }
}


// MARK: - Skin labels

/// The labels the skin shows for a choice parameter (replacementStrings), one per line in value order.
private struct SkinLabelsEditor: View {
    let skin: SkinDocument
    let parameter: PluginParameter
    @State private var text = ""

    var body: some View {
        if parameter.isChoice || parameter.kind == .bool {
            VStack(alignment: .leading, spacing: 4) {
                Text("Skin labels").font(.caption.weight(.semibold))
                Text(skin.labels(forParameter: parameter.index) == nil
                     ? "No labels: the MPC shows the plugin's own text."
                     : "One label per line, in value order.")
                    .font(.caption2).foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.system(.caption, design: .monospaced)).frame(height: 90)
                    .scrollContentBackground(.hidden).background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                HStack {
                    Button("Apply") {
                        let lines = text.split(separator: "\n").map(String.init)
                        skin.setLabels(lines.isEmpty ? nil : lines, forParameter: parameter.index)
                    }
                    Button("From plugin choices") { text = parameter.choices.joined(separator: "\n") }
                        .disabled(parameter.choices.isEmpty)
                    Button("Remove") { skin.setLabels(nil, forParameter: parameter.index); text = "" }
                }
                .controlSize(.small)
            }
            .disabled(!skin.isEditable)
            .onAppear { text = (skin.labels(forParameter: parameter.index) ?? []).joined(separator: "\n") }
        }
    }
}
