//
//  LibraryCard.swift
//  MPC UI Studio
//
//  A Studio library item, drawn in the current theme. Click to add it, or drag it onto the canvas.
//

import SwiftUI

struct LibraryCard: View {
    let item: LibraryItem
    let theme: Theme
    let action: () -> Void
    @State private var thumbnail: CGImage?

    var body: some View {
        ThumbnailCard(title: item.title, detail: item.subtitle, thumbnail: thumbnail, background: theme.page.color,
                      help: "Add \"\(item.title)\" to the page. You can also drag it onto the canvas", action: action) {
            ProgressView().controlSize(.small)
        }
        .task(id: theme) { thumbnail = await item.renderPreview(theme) }
    }
}
