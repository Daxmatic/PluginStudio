//
//  ThemeEditor.swift
//  MPC UI Studio
//
//  Edit the colours and outline width of the chosen theme. Each change gives the theme its own id, so the
//  pictures drawn from now on never replace files that widgets already placed are using.
//

import SwiftUI

struct ThemeEditor: View {
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Edit colours", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 6) {
                ColourRow(title: "Page", colour: binding(\.page))
                ColourRow(title: "Panel", colour: binding(\.panel))
                ColourRow(title: "Outline", colour: outline)
                ColourRow(title: "Track", colour: binding(\.track))
                ColourRow(title: "Accent", colour: binding(\.accent))
                ColourRow(title: "Text", colour: binding(\.text))
                ColourRow(title: "Names", colour: binding(\.textMuted))
                ColourRow(title: "Cap", colour: cap)
                HStack {
                    Text("Outline width").font(.caption)
                    Slider(value: width, in: 0.5...4, step: 0.25)
                    Text(model.theme.outline, format: .number.precision(.fractionLength(2))).font(.caption).monospacedDigit()
                }
                if model.theme.isCustom {
                    Button("Reset to \(model.themeBase.name)") { model.theme = model.themeBase }
                        .controlSize(.small)
                }
            }
            .padding(.top, 4)
        }
        .font(.callout)
    }

    private func edit(_ change: (inout Theme) -> Void) {
        model.theme = model.theme.customised(from: model.themeBase, change)
    }

    private func binding(_ key: WritableKeyPath<Theme, RGBA>) -> Binding<Color> {
        Binding(get: { model.theme[keyPath: key].color }, set: { new in edit { $0[keyPath: key] = RGBA(new) } })
    }

    /// The hairlines round panels and the edges of caps and thumbs move together.
    private var outline: Binding<Color> {
        Binding(get: { model.theme.panelEdge.color }, set: { new in
            edit { $0.panelEdge = RGBA(new); $0.capEdge = RGBA(new) }
        })
    }

    /// The top and bottom of the cap gradient keep their relation: the bottom is the top, darkened.
    private var cap: Binding<Color> {
        Binding(get: { model.theme.capTop.color }, set: { new in
            edit {
                let top = RGBA(new)
                $0.capTop = top
                $0.capBottom = top.mixed(with: RGBA(0x000000), 0.35)
            }
        })
    }

    private var width: Binding<Double> {
        Binding(get: { model.theme.outline }, set: { new in edit { $0.outline = new } })
    }
}

private struct ColourRow: View {
    let title: String
    @Binding var colour: Color

    var body: some View {
        ColorPicker(title, selection: $colour, supportsOpacity: false)
    }
}
