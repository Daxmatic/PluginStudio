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
                FoldChevron(isOpen: isOpen)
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

/// The chevron of a fold heading: points right when folded, down when open. Shared with ClickableDisclosureStyle.
struct FoldChevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            .frame(width: 12)
    }
}
