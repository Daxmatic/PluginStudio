//
//  ParamEditForm.swift
//  MPC UI Studio
//
//  Editing one parameter's declaration in the C++ source.
//

import SwiftUI

struct ParamEditForm: View {
    let editor: ParamsEditor
    let parameter: PluginParameter
    @State private var draft = ParamSource.Fields()
    @State private var choiceText = ""

    private static let units = ["", "Hz", "dB", "%", "ms", "s", "st", "cents", "BPM"]

    private var declaration: ParamSource.Declaration? { editor.declaration(for: parameter) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let declaration {
                let original = ParamSource.fields(of: declaration)
                Text("\(declaration.kind.rawValue) in \(declaration.file.lastPathComponent):\(declaration.line)")
                    .font(.caption).foregroundStyle(.secondary)
                if original.name != nil { ParamField(title: "Name", text: $draft[text: \.name]) }
                if original.unit != nil || declaration.kind.isNumeric {
                    ParamField(title: "Unit", text: $draft[text: \.unit], suggestions: Self.units)
                }
                if declaration.kind.isNumeric {
                    HStack {
                        ParamField(title: "Min", text: $draft[text: \.min])
                        ParamField(title: "Max", text: $draft[text: \.max])
                    }
                    HStack {
                        ParamField(title: "Default", text: $draft[text: \.defaultValue])
                        if original.decimals != nil || declaration.kind == .float {
                            ParamField(title: "Decimals", text: $draft[text: \.decimals])
                        }
                    }
                } else if declaration.kind == .choice {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choices (one per line)").font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: $choiceText)
                            .font(.system(.body, design: .monospaced)).frame(height: 90)
                            .scrollContentBackground(.hidden).background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                    }
                    ParamField(title: "Default (index)", text: $draft[text: \.defaultValue])
                } else {
                    ParamField(title: "Default (true/false)", text: $draft[text: \.defaultValue])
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

/// A titled text field, with a menu of common values when there are any. Its inputs are plain values and a
/// keypath binding, so it is only rebuilt when its own text changes; an open menu is not torn down by
/// redraws elsewhere in the form.
private struct ParamField: View {
    let title: String
    @Binding var text: String
    var suggestions: [String] = []

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            TextField(title, text: $text).textFieldStyle(.roundedBorder)
            if !suggestions.isEmpty {
                Menu {
                    ForEach(suggestions, id: \.self) { value in
                        Button(value.isEmpty ? "(none)" : value) { text = value }
                    }
                } label: {
                    Label("\(title) suggestions", systemImage: "chevron.down.circle").labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }
}

nonisolated extension ParamSource.Fields {
    /// A field as editable text: a missing value reads as empty.
    subscript(text key: WritableKeyPath<Self, String?>) -> String {
        get { self[keyPath: key] ?? "" }
        set { self[keyPath: key] = newValue }
    }
}
