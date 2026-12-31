//
//  PageStateBar.swift
//  MPC UI Studio
//
//  Above the canvas, for a page whose look depends on a parameter (the MPE page: MPE On off or on): pick the state
//  to view and edit. The canvas then shows, and lets you select, only what the MPC shows in that state.
//

import SwiftUI

struct PageStateBar: View {
    @Bindable var skin: SkinDocument

    var body: some View {
        let states = skin.pageStates
        if !states.isEmpty {
            HStack(spacing: 16) {
                ForEach(states) { state in
                    Picker(state.name, selection: step(of: state)) {
                        ForEach(state.labels.indices, id: \.self) { index in
                            Text(state.labels[index]).tag(index)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                Spacer()
                Toggle("New items only in this state", isOn: $skin.newItemsInViewedStateOnly)
                    .toggleStyle(.checkbox)
                    .help("Items you add show on the MPC only in the state viewed here")
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }

    private func step(of state: PageState) -> Binding<Int> {
        Binding(
            get: { skin.viewedStep(of: state.parameter, count: state.labels.count) },
            set: { step in
                skin.viewedStates[state.parameter] = step
                // What the new state leaves out can't stay selected.
                let hidden = Set(skin.currentTab?.nodes.filter { skin.isHiddenByState($0) }.map(\.id) ?? [])
                skin.selection.subtract(hidden)
            }
        )
    }
}
