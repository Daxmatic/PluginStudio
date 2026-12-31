//
//  ThumbnailCard.swift
//  MPC UI Studio
//
//  The card used by the Library and My Components grids and the Swap popover: the widget's picture on a
//  tile in the page colour, its name and one line of detail. Clicking it inserts (or swaps in) the widget.
//

import SwiftUI

struct ThumbnailCard<Placeholder: View>: View {
    let title: String
    let detail: String
    /// Drawn at 2× so it stays sharp on Retina screens.
    let thumbnail: CGImage?
    let background: Color
    let help: String
    let action: () -> Void
    /// The picture tile's height: 96 in the side panels, larger in the component browser.
    var tileHeight: CGFloat = 96
    /// Shown until the thumbnail is ready, or when there is none.
    @ViewBuilder let placeholder: Placeholder

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                CardTile(background: background, height: tileHeight) {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 2)
                            .resizable().interpolation(.high).scaledToFit().padding(10)
                    } else {
                        placeholder
                    }
                }
                VStack(spacing: 1) {
                    Text(title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(detail).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2).multilineTextAlignment(.center)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

/// The picture tile of a library card: rounded, in `background`, with a faint edge. Used by ThumbnailCard and StyleCard.
struct CardTile<Content: View>: View {
    let background: Color
    let height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(background)
            content
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary) }
    }
}
