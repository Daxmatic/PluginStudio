//
//  PopoverMenu.swift
//  MPC UI Studio
//
//  A button that lists its choices in a popover. Used instead of SwiftUI's `Menu`, which on macOS 27
//  sometimes vanishes again a moment after it opens; a popover stays until you pick something or click
//  elsewhere. Long lists scroll.
//

import SwiftUI

struct PopoverMenu<Face: View, Content: View>: View {
    /// Keep the surrounding button style (toolbars, bordered buttons); otherwise it is drawn borderless.
    var keepsButtonStyle = false
    @ViewBuilder let label: () -> Face
    /// The choices. Call `close` after acting so the popover goes away.
    @ViewBuilder let content: (_ close: @escaping () -> Void) -> Content
    @State private var isShown = false

    var body: some View {
        Group {
            if keepsButtonStyle {
                button
            } else {
                button.buttonStyle(.borderless)
            }
        }
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content { isShown = false }
                }
                .padding(5)
            }
            .frame(minWidth: 150, maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var button: some View {
        Button { isShown.toggle() } label: { label() }
    }
}

extension PopoverMenu where Face == Label<Text, Image> {
    /// An icon-only button; `title` is what VoiceOver reads.
    init(title: String, systemImage: String, keepsButtonStyle: Bool = false,
         @ViewBuilder content: @escaping (_ close: @escaping () -> Void) -> Content) {
        self.keepsButtonStyle = keepsButtonStyle
        self.label = { Label(title, systemImage: systemImage) }
        self.content = content
    }
}

/// One choice in a `PopoverMenu`, highlighted under the pointer like a menu item.
struct PopoverMenuItem: View {
    let title: String
    var isChecked = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        let lit = isHovered && isEnabled
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.caption).opacity(isChecked ? 1 : 0)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(lit ? Color.white : isEnabled ? Color.primary : Color.secondary)
            .background(lit ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }
}

/// A small heading between groups of choices in a `PopoverMenu`.
struct PopoverMenuHeading: View {
    let title: String

    var body: some View {
        Text(title).font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 2)
    }
}
