//
//  ClickableDisclosureStyle.swift
//  MPC UI Studio
//
//  Disclosure groups that open and close when you click anywhere on their title, not only on the small chevron.
//

import SwiftUI

struct ClickableDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .frame(width: 12)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if configuration.isExpanded {
                configuration.content
                    .padding(.leading, 18)
            }
        }
    }
}

extension DisclosureGroupStyle where Self == ClickableDisclosureStyle {
    static var clickable: ClickableDisclosureStyle { ClickableDisclosureStyle() }
}
