//
//  ThemePicker.swift
//  MPC UI Studio
//
//  The theme and accent new library widgets are drawn in.
//

import SwiftUI

struct ThemePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Theme").font(.headline)
            HStack(spacing: 10) {
                ForEach(Theme.all) { base in
                    let selected = model.theme.id == base.id
                    Button {
                        model.theme = base.withAccent(model.theme.accent)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 3) {
                                swatch(base.page); swatch(base.panel); swatch(base.capTop); swatch(base.text); swatch(model.theme.accent)
                            }
                            Text(base.name).font(.callout.weight(.semibold))
                            Text(base.tagline).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? Color.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .help("Use the \(base.name) theme for new widgets")
                }
            }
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

    private func swatch(_ c: RGBA) -> some View {
        Circle().fill(c.color).frame(width: 14, height: 14).overlay { Circle().strokeBorder(.black.opacity(0.2)) }
    }
}
