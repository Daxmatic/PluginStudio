//
//  ToggleChips.swift
//  MPC UI Studio
//
//  A wrapping row of chips where at most one is chosen: click one to choose it, click it again to clear it.
//

import SwiftUI

struct ToggleChips: View {
    let options: [(name: String, count: Int)]
    @Binding var selection: String?

    var body: some View {
        WrappingTabs(spacing: 4) {
            ForEach(options, id: \.name) { option in
                let isOn = selection == option.name
                Button {
                    selection = isOn ? nil : option.name
                } label: {
                    ChipLabel(isSelected: isOn) {
                        Text("\(option.name) · \(option.count)")
                    }
                }
                .buttonStyle(.plain)
                .help(isOn ? "Show all again" : "Show only \(option.name)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}
