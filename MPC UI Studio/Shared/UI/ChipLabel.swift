//
//  ChipLabel.swift
//  MPC UI Studio
//
//  The look of one chip in a row of choices (ChipPicker, and the tabs of the Studio's right panel):
//  rounded, tinted with the accent colour when selected.
//

import SwiftUI

struct ChipLabel<Content: View>: View {
    let isSelected: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(isSelected ? Color.accentColor.opacity(0.25) : .clear, in: .rect(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.25))
            }
            .contentShape(.rect(cornerRadius: 7))
    }
}
