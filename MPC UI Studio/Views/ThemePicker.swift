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
            Text(model.theme.tagline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            ThemeEditor()
        }
    }

    /// Picking a theme takes its own accent too; Edit colours changes it afterwards.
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
