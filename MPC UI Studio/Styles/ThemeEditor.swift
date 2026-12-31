//
//  ThemeEditor.swift
//  MPC UI Studio
//
//  Edit the colours and outline width of the chosen theme. Click a colour to edit it in the shared colour
//  panel beside the Inspector. Each change gives the theme its own id, so the pictures drawn from now on
//  never replace files that widgets already placed are using.
//

import SwiftUI

struct ThemeEditor: View {
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    /// The parts of a theme that can be edited.
    private enum Role: String, CaseIterable, Identifiable {
        case page = "Page", panel = "Panel", outline = "Outline", track = "Track", accent = "Accent"
        case text = "Text", names = "Names", cap = "Cap"
        var id: String { rawValue }
    }

    var body: some View {
        DisclosureGroup("Edit colours", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Role.allCases) { item in
                    ColourField(id: "theme.\(item.rawValue)", title: item.rawValue,
                                read: { colour(of: item) }, write: { set($0, for: item) })
                }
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

    private func colour(of role: Role) -> RGBA {
        let theme = model.theme
        switch role {
        case .page: return theme.page
        case .panel: return theme.panel
        case .outline: return theme.panelEdge
        case .track: return theme.track
        case .accent: return theme.accent
        case .text: return theme.text
        case .names: return theme.textMuted
        case .cap: return theme.capTop
        }
    }

    private func set(_ new: RGBA, for role: Role) {
        edit { theme in
            switch role {
            case .page: theme.page = new
            case .panel: theme.panel = new
            // The hairlines round panels and the edges of caps and thumbs move together.
            case .outline: theme.panelEdge = new; theme.capEdge = new
            case .track: theme.track = new
            case .accent: theme.accent = new
            case .text: theme.text = new
            case .names: theme.textMuted = new
            // The bottom of the cap gradient is the top, darkened.
            case .cap: theme.capTop = new; theme.capBottom = new.mixed(with: RGBA(0x000000), 0.35)
            }
        }
    }

    private func edit(_ change: (inout Theme) -> Void) {
        model.theme = model.theme.customised(from: model.themeBase, change)
    }

    private var width: Binding<Double> {
        Binding(get: { model.theme.outline }, set: { new in edit { $0.outline = new } })
    }
}
