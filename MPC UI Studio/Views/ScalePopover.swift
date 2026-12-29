//
//  ScalePopover.swift
//  MPC UI Studio
//
//  Scale one widget, artwork included, by a percentage or to fit its Q-Link row.
//

import SwiftUI

struct ScalePopover: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    let dismiss: () -> Void
    @State private var percent = 100.0

    private var row: CGRect? { skin.currentTab?.row(containing: node.rect) }
    private var resulting: CGSize { CGSize(width: node.rect.width * percent / 100, height: node.rect.height * percent / 100) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scale “\(node.name)”").font(.headline)
            Text("Keeps the proportions, the centre and the parameter binding, and redraws the artwork.")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                Slider(value: $percent, in: 25...200, step: 1)
                Text("\(Int(percent)) %").monospacedDigit().frame(width: 52, alignment: .trailing)
            }
            Text("\(Int(node.rect.width)) × \(Int(node.rect.height))  →  \(Int(resulting.width.rounded())) × \(Int(resulting.height.rounded()))")
                .font(.callout.monospacedDigit())

            HStack {
                if let row {
                    Button("Fit to row") {
                        // As tall as the row allows (with its padding); the model keeps it inside the row.
                        let target = CGRect(x: node.rect.midX - row.width / 2, y: row.minY, width: row.width, height: row.height)
                        model.scale(node, toFit: target, within: row)
                        dismiss()
                    }
                    .help("Largest size that fits inside the Q-Link row with a margin")
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .help("Close without scaling")
                Button("Apply") {
                    let size = resulting
                    let target = CGRect(x: node.rect.midX - size.width / 2, y: node.rect.midY - size.height / 2,
                                        width: size.width, height: size.height)
                    model.scale(node, toFit: target, within: row)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(abs(percent - 100) < 1)
                    .help("Scale the widget to this size")
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}
