//
//  QLinkFramesSection.swift
//  MPC UI Studio
//
//  The dashed orange focus frames of a page: one per row or column of Q-Links. Their position and length
//  can be typed here, and the page's components are fitted to the new frames straight away.
//

import SwiftUI

struct QLinkFramesSection: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let tab: SkinTab
    let rows: Bool
    @AppStorage("qlinkFramesAutoFit") private var autoFit = true

    var body: some View {
        let frames = tab.qlinkBounds
        DisclosureGroup("Focus frames (\(frames.count))") {
            VStack(alignment: .leading, spacing: 8) {
                Text(rows ? "Each frame surrounds one row. Change its length to make the row longer or shorter."
                          : "Each frame surrounds one column. Change its length to make the column longer or shorter.")
                    .font(.caption).foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
                    GridRow {
                        Text("")
                        ForEach(["X", "Y", "Width", "Height"], id: \.self) { Text($0).font(.caption2).foregroundStyle(.secondary) }
                    }
                    ForEach(frames.indices, id: \.self) { i in
                        GridRow {
                            Text("\(i + 1)").font(.caption).foregroundStyle(.secondary)
                            field(frames, i, \.origin.x)
                            field(frames, i, \.origin.y)
                            field(frames, i, \.size.width)
                            field(frames, i, \.size.height)
                        }
                    }
                }
                Toggle("Fit components to the frames", isOn: $autoFit)
                    .toggleStyle(.checkbox).font(.caption)
                    .help("After a frame changes, move and shrink the page's components so each one lies inside its frame")
                HStack {
                    Button("Fit now") { model.fitPageToSlots() }
                        .help("Fit the page's components into the current frames")
                    Button("Reset frames") { apply(QLinks.groupBounds(rows: rows).compactMap(RectString.parse)) }
                        .help("Back to the standard frames around the slot grid")
                }
                .controlSize(.small)
            }
            .padding(.top, 4)
        }
        .disabled(!skin.isEditable)
    }

    private func field(_ frames: [CGRect], _ i: Int, _ key: WritableKeyPath<CGRect, CGFloat>) -> some View {
        TextField("", value: Binding(
            get: { Double(frames[i][keyPath: key]) },
            set: { value in
                var copy = frames
                copy[i][keyPath: key] = CGFloat(max(0, value))
                apply(copy)
            }), format: .number.precision(.fractionLength(0...1)))
            .textFieldStyle(.roundedBorder).font(.caption.monospacedDigit())
            .frame(minWidth: 44)
    }

    /// Write the frames, then fit the components to them as part of the same undo step.
    private func apply(_ frames: [CGRect]) {
        let mark = skin.undoMark
        skin.setQLinkFrames(frames, for: tab)
        if autoFit, let fresh = skin.currentTab, fresh.id == tab.id { model.fitPageToSlots() }
        skin.collapseUndo(since: mark)
    }
}
