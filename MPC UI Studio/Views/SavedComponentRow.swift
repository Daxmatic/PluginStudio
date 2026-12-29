//
//  SavedComponentRow.swift
//  MPC UI Studio
//
//  A saved component as one line: a small picture, its name and size. The compact alternative to the cards,
//  for a library with many entries.
//

import SwiftUI

struct SavedComponentRow: View {
    let component: SavedComponent
    let store: ComponentStore
    let theme: Theme
    let action: () -> Void
    @State private var thumbnail: CGImage?

    private var detail: String {
        component.source.isEmpty ? "\(Int(component.size.width)) × \(Int(component.size.height))" : "from \(component.source)"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5).fill(theme.page.color)
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 2).resizable().interpolation(.high).scaledToFit().padding(3)
                    }
                }
                .frame(width: 44, height: 30)
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.quaternary) }
                Text(component.name).lineLimit(1)
                Spacer(minLength: 4)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Insert “\(component.name)” into the skin. Right-click for rename and delete")
        .accessibilityLabel(component.name)
        .accessibilityHint(detail)
        .task(id: component) {
            thumbnail = store.cachedThumbnail(for: component)
            if thumbnail == nil { thumbnail = await store.loadThumbnail(for: component) }
        }
    }
}
