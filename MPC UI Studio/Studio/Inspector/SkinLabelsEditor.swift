//
//  SkinLabelsEditor.swift
//  MPC UI Studio
//

import SwiftUI

/// The labels the skin shows for a choice parameter (replacementStrings), one per line in value order.
struct SkinLabelsEditor: View {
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
                    Button("Apply", action: apply)
                    Button("From plugin choices") { text = parameter.choices.joined(separator: "\n") }
                        .disabled(parameter.choices.isEmpty)
                    Button("Remove", action: remove)
                }
                .controlSize(.small)
            }
            .disabled(!skin.isEditable)
            .onAppear { text = (skin.labels(forParameter: parameter.index) ?? []).joined(separator: "\n") }
        }
    }

    private func apply() {
        let lines = text.split(separator: "\n").map(String.init)
        skin.setLabels(lines.isEmpty ? nil : lines, forParameter: parameter.index)
    }

    private func remove() {
        skin.setLabels(nil, forParameter: parameter.index)
        text = ""
    }
}
