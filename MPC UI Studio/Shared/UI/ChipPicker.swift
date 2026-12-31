//
//  ChipPicker.swift
//  MPC UI Studio
//
//  One choice out of a few, as chips that wrap instead of a segmented control that clips.
//

import SwiftUI

/// A choice shown as buttons that wrap onto a second row when the panel is narrow, so every name stays
/// readable (a segmented picker would clip the last one).
struct ChipPicker<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        WrappingTabs(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                Button { selection = option.value } label: {
                    ChipLabel(isSelected: selection == option.value) { Text(option.title) }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option.value ? .isSelected : [])
            }
        }
    }
}
