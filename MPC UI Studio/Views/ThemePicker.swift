//
//  ThemePicker.swift
//  MPC UI Studio
//
//  The theme and accent new library widgets are drawn in: the two studio themes, the SDK's official kits and
//  every installed style, in one compact drop-down. The library previews below follow the choice.
//

import SwiftUI

struct ThemePicker: View {
    @Environment(AppModel.self) private var model

    private var styleThemes: [Theme] { model.styles.styles.map(Theme.from) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Theme").font(.headline)
                Picker("Theme", selection: themeID) {
                    Section("Studio") { options(Theme.all) }
                    Section("SDK kits") { options(Theme.sdkKits) }
                    if !styleThemes.isEmpty {
                        Section("Styles") { options(styleThemes) }
                    }
                }
                .labelsHidden()
                .help("The colours new library widgets are drawn in")
            }
            ThemeSwatches(theme: model.theme)
            ThemeEditor()
            Text("Accent").font(.caption).foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(Theme.accentChoices, id: \.name) { choice in
                    Button {
                        model.theme = model.theme.withAccent(choice.colour)
                    } label: {
                        Circle().fill(choice.colour.color).frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.white.opacity(model.theme.accent == choice.colour ? 0.9 : 0), lineWidth: 2))
                            .overlay(Circle().strokeBorder(.black.opacity(0.25)))
                    }
                    .buttonStyle(.plain)
                    .help(choice.name)
                }
            }
        }
    }

    /// Picking a theme takes its own accent too; the accent dots change it afterwards.
    private var themeID: Binding<String> {
        Binding(
            get: { model.themeBase.id },
            set: { id in
                if let theme = (Theme.all + Theme.sdkKits + styleThemes).first(where: { $0.id == id }) { model.theme = theme; model.themeBase = theme }
            })
    }

    private func options(_ themes: [Theme]) -> some View {
        ForEach(themes) { theme in
            Text(theme.name).tag(theme.id)
        }
    }
}

/// The chosen theme at a glance: its colours and what it is.
private struct ThemeSwatches: View {
    let theme: Theme

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(Array([theme.page, theme.panel, theme.capTop, theme.text, theme.accent].enumerated()), id: \.offset) { _, colour in
                    Circle().fill(colour.color).frame(width: 14, height: 14).overlay { Circle().strokeBorder(.black.opacity(0.2)) }
                }
            }
            Text(theme.tagline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
