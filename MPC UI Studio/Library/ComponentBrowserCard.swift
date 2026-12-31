//
//  ComponentBrowserCard.swift
//  MPC UI Studio
//
//  A saved component in the browser window: a large picture, drawn off the main thread at twice the side panel's
//  size so it stays sharp. Kept by the card only, so closing the window frees them.
//

import SwiftUI

struct ComponentBrowserCard: View {
    let component: SavedComponent
    let theme: Theme
    let enabled: Bool
    let action: () -> Void
    @State private var thumbnail: CGImage?

    private var detail: String {
        let style = ComponentFilter.style(of: component)
        return style == "Other" ? component.kind : "\(style) · \(component.kind)"
    }

    var body: some View {
        ThumbnailCard(title: component.name, detail: detail, thumbnail: thumbnail, background: theme.page.color,
                      help: enabled ? "Insert “\(component.name)” on the page" : "This skin is read-only",
                      action: action, tileHeight: 150) {
            ProgressView().controlSize(.small)
        }
        .disabled(!enabled)
        .task(id: component) {
            thumbnail = await Self.render(component)
        }
    }

    @concurrent
    private static func render(_ component: SavedComponent) async -> CGImage? {
        ComponentStore.thumbnail(of: component, maxSize: CGSize(width: 560, height: 280))
    }
}
