//
//  StyleCard.swift
//  MPC UI Studio
//
//  One style in Library > Styles: its page background and the buttons that apply it.
//

import SwiftUI

struct StyleCard: View {
    let style: LibraryStyle
    let pageName: String
    let enabled: Bool
    let onPage: () -> Void
    let onAll: () -> Void
    @State private var preview: NSImage?

    var body: some View {
        VStack(spacing: 6) {
            CardTile(background: Color(white: 0.15), height: 84) {
                if let preview {
                    Image(nsImage: preview).resizable().scaledToFill().frame(height: 84)
                }
            }
            .allowsHitTesting(false)
            Text(style.title).font(.callout.weight(.medium)).lineLimit(1)
            HStack(spacing: 6) {
                Button(action: onPage) { Text("This page").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .help("Restyle “\(pageName)” with \(style.title)")
                Button(action: onAll) { Text("All pages").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .help("Restyle every page with \(style.title)")
            }
            .controlSize(.small)
            .disabled(!enabled)
        }
        .task(id: style.id) {
            preview = await Self.loadPreview(style.backgroundImage)
        }
    }

    /// The page background is a full 1280 × 628 PNG: decode it off the main actor.
    @concurrent
    private static func loadPreview(_ url: URL) async -> NSImage? {
        NSImage(contentsOf: url)
    }
}
