//
//  ParamRow.swift
//  MPC UI Studio
//
//  One parameter in the Params panel: a summary line that opens its editors. Each row is its own view with
//  small, comparable inputs, so a change elsewhere (a preview value, another row, the issue list) does not
//  rebuild an open row, and a menu open inside it stays open.
//

import SwiftUI

struct ParamRow: View {
    let parameter: PluginParameter
    let used: Int
    let hasIssues: Bool
    let editor: ParamsEditor
    let skin: SkinDocument
    let playState: PlayState
    @Binding var selected: Int?
    @Binding var playing: Bool

    private var isOpen: Bool { selected == parameter.index }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Text("\(parameter.index)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(parameter.name).lineLimit(1)
                        Text(summary).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    ParamPreviewSlider(index: parameter.index, skin: skin, playState: playState, playing: $playing)
                    Text(used == 0 ? "unused" : "\(used)×")
                        .font(.caption2).foregroundStyle(used == 0 ? .orange : .secondary)
                        .help(used == 0 ? "No widget is wired to this parameter" : "Widgets wired to this parameter")
                    if hasIssues {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                            .accessibilityLabel("Has issues")
                    }
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                ParamDetails(parameter: parameter, editor: editor, skin: skin)
            }
        }
    }

    private var summary: String {
        let p = parameter
        var parts = [p.kind == .unknown ? "?" : p.kind.rawValue]
        if p.isChoice { parts.append("\(p.choices.count) choices") }
        else if let lo = p.minValue, let hi = p.maxValue { parts.append("\(Self.format(lo))…\(Self.format(hi))") }
        if !p.unit.isEmpty { parts.append(p.unit) }
        if let id = p.stringID { parts.append(id) }
        return parts.joined(separator: " · ")
    }

    private func toggle() {
        selected = isOpen ? nil : parameter.index
    }

    private static func format(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%g", v) }
}

/// The open part of a row: the plugin's choices, the skin's labels and the source editor.
private struct ParamDetails: View {
    let parameter: PluginParameter
    let editor: ParamsEditor
    let skin: SkinDocument

    var body: some View {
        if parameter.isChoice, !parameter.choices.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Plugin choices (\(parameter.choices.count))").font(.caption.weight(.semibold))
                Text(parameter.choices.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.top, 8)
        }
        SkinLabelsEditor(skin: skin, parameter: parameter)
            .padding(.horizontal, 12).padding(.top, 8)
        ParamEditForm(editor: editor, parameter: parameter)
            .padding(12)
            .background(.background.tertiary)
    }
}

/// The preview slider. On its own so moving it (or playing) redraws only the slider, not the row around it.
private struct ParamPreviewSlider: View {
    let index: Int
    let skin: SkinDocument
    let playState: PlayState
    @Binding var playing: Bool

    var body: some View {
        Slider(value: Binding(get: { playState.value(for: index, params: skin.params) }, set: move), in: 0...1)
            .controlSize(.mini).frame(width: 70)
            .accessibilityLabel("Preview value")
            .help("Preview this parameter on the canvas (turns Play on)")
    }

    private func move(_ value: Double) {
        playState.set(value, for: index)
        playing = true
    }
}
