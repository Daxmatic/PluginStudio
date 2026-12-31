//
//  SavedComponentCard.swift
//  MPC UI Studio
//
//  A component from My Components. Its thumbnail is drawn off the main thread and cached by the store.
//

import SwiftUI

struct SavedComponentCard: View {
    let component: SavedComponent
    let store: ComponentStore
    let theme: Theme
    let action: () -> Void
    @State private var thumbnail: CGImage?

    private var detail: String {
        component.source.isEmpty ? "\(Int(component.size.width)) × \(Int(component.size.height))" : "from \(component.source)"
    }

    var body: some View {
        ThumbnailCard(title: component.name, detail: detail, thumbnail: thumbnail, background: theme.page.color,
                      help: "Insert “\(component.name)” into the skin. Right-click for rename and delete", action: action) {
            Image(systemName: "square.dashed").foregroundStyle(.secondary)
        }
        .task(id: component) {
            thumbnail = store.cachedThumbnail(for: component)
            if thumbnail == nil { thumbnail = await store.loadThumbnail(for: component) }
        }
    }
}
