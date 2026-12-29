//
//  ThemeEditor.swift
//  MPC UI Studio
//
//  Edit the colours and outline width of the chosen theme. Click a colour to edit it in the picker below
//  the list (no floating window). Each change gives the theme its own id, so the pictures drawn from now on
//  never replace files that widgets already placed are using.
//

import SwiftUI

struct ThemeEditor: View {
    @Environment(AppModel.self) private var model
    @State private var expanded = false
    @State private var role: Role = .accent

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
                    Button { role = item } label: {
                        HStack(spacing: 8) {
                            Circle().fill(colour(of: item).color).frame(width: 16, height: 16)
                                .overlay { Circle().strokeBorder(.black.opacity(0.25)) }
                            Text(item.rawValue)
                            Spacer()
                            Text(colour(of: item).hex).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2).padding(.horizontal, 6)
                        .background(role == item ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                InlineColourPicker(colour: Binding(get: { colour(of: role) }, set: { set($0, for: role) }))
                if role == .accent {
                    FlowLayout(spacing: 8) {
                        ForEach(Theme.accentChoices, id: \.name) { choice in
                            Button { set(choice.colour, for: .accent) } label: {
                                Circle().fill(choice.colour.color).frame(width: 20, height: 20)
                                    .overlay { Circle().strokeBorder(.black.opacity(0.25)) }
                            }
                            .buttonStyle(.plain)
                            .help(choice.name)
                        }
                    }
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
