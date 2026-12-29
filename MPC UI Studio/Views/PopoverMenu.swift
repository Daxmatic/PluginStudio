//
//  PopoverMenu.swift
//  MPC UI Studio
//
//  A small icon button that lists its choices in a popover. Used instead of an icon-only SwiftUI `Menu`,
//  which on macOS 27 sometimes vanishes again a moment after it opens; a popover stays until you pick
//  something or click elsewhere.
//

import SwiftUI

struct PopoverMenu<Content: View>: View {
    let title: String
    let systemImage: String
    /// The choices. Call `close` after acting so the popover goes away.
    @ViewBuilder let content: (_ close: @escaping () -> Void) -> Content
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            Label(title, systemImage: systemImage).labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                content { isShown = false }
            }
            .padding(5)
            .frame(minWidth: 150, alignment: .leading)
        }
    }
}

/// One choice in a `PopoverMenu`, highlighted under the pointer like a menu item.
struct PopoverMenuItem: View {
    let title: String
    var isChecked = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.caption).opacity(isChecked ? 1 : 0)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(isHovered ? Color.white : Color.primary)
            .background(isHovered ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }
}
