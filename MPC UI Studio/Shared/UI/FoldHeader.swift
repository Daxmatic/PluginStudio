//
//  FoldHeader.swift
//  MPC UI Studio
//
//  A heading that folds the group under it. Click anywhere on it. Used where only one group is open at a time.
//

import SwiftUI

struct FoldHeader: View {
    let title: String
    let count: Int
    let isOpen: Bool
    /// True where opening one group folds the others (it only changes the hint).
    var closesOthers = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                Text("\(title) · \(count)").font(.callout.weight(.semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Fold \(title)" : (closesOthers ? "Show \(title); the other groups fold" : "Show \(title)"))
        .accessibilityValue(isOpen ? "expanded" : "collapsed")
    }
}

extension ComponentStore {
    /// The saved components under their kind, kinds in a fixed order.
    var groupedByKind: [(kind: String, items: [SavedComponent])] {
        let order = ["Knobs", "Bipolar knobs", "Menu knobs", "Faders", "Vertical sliders", "Horizontal sliders", "Toggles", "Buttons", "Buttons with text", "Radio buttons", "Combo boxes", "Overlays", "Displays", "Text", "Pictures", "Groups", "Other"]
        let byKind = Dictionary(grouping: components, by: \.kind)
        return order.compactMap { kind in byKind[kind].map { (kind, $0) } }
            + byKind.keys.filter { !order.contains($0) }.sorted().map { ($0, byKind[$0] ?? []) }
    }
}
