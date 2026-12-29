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
    @State private var expanded = true
    @AppStorage("qlinkFramesAutoFit") private var autoFit = true

    var body: some View {
        let frames = tab.qlinkBounds
        DisclosureGroup("Focus areas (\(frames.count))", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Drag an area on the page to move it, or its handles to resize it. The arrow keys nudge the selected area. Or type the numbers here.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(frames.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        Button { skin.frameSelection = i } label: {
                            Text("Area \(i + 1)")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(skin.frameSelection == i ? Color.yellow : Color.clear, in: Capsule())
                                .foregroundStyle(skin.frameSelection == i ? Color.black : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .help("Select this area on the page")
                        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                            GridRow {
                                field("X", frames, i, \.origin.x)
                                field("Y", frames, i, \.origin.y)
                            }
                            GridRow {
                                field("Width", frames, i, \.size.width)
                                field("Height", frames, i, \.size.height)
                            }
                        }
                    }
                }
                Toggle("Fit components to the frames", isOn: $autoFit)
                    .toggleStyle(.checkbox).font(.caption)
                    .help("After a frame changes, move and shrink the page's components so each one lies inside its frame")
                HStack {
                    Button("Fit now") { model.fitPageToSlots() }
                        .help("Fit the page's components into the current frames")
                    Button("Add area", action: addArea)
                        .disabled(frames.count >= QLinks.maxAreas)
                        .help("One more area, around the next \(rows ? "row" : "column") (at most \(QLinks.maxAreas), one per bank of four knobs)")
                    Button("Remove last area") { apply(Array(frames.dropLast())) }
                        .disabled(frames.isEmpty)
                    Button("Rebuild from layout") {
                        let rebuilt = QLinks.areasMatchingLayout(tab, rows: rows)
                        apply(rebuilt.isEmpty ? QLinks.groupBounds(rows: rows).compactMap(RectString.parse) : rebuilt)
                        skin.frameSelection = nil
                    }
                    .help("Replace the areas with one padded frame per \(rows ? "row" : "column") that has controls in it")
                }
                .controlSize(.small)
            }
            .padding(.top, 4)
        }
        .disabled(!skin.isEditable)
    }

    /// A number box with up/down arrows: each click moves the value by 5 px.
    private func field(_ title: String, _ frames: [CGRect], _ i: Int, _ key: WritableKeyPath<CGRect, CGFloat>) -> some View {
        let value = Binding(
            get: { Double(frames[i][keyPath: key]) },
            set: { new in
                var copy = frames
                copy[i][keyPath: key] = CGFloat(max(0, new))
                apply(copy)
            })
        return HStack(spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
            TextField("", value: value, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder).font(.caption.monospacedDigit())
                .frame(minWidth: 46)
            Stepper("", value: value, in: 0...1280, step: 5)
                .labelsHidden()
                .help("Up or down by 5 px")
        }
    }

    private func addArea() {
        var frames = tab.qlinkBounds
        guard frames.count < QLinks.maxAreas else { return }
        frames.append(QLinks.newArea(index: frames.count, rows: rows))
        apply(frames)
        skin.frameSelection = frames.count - 1
    }

    /// Write the frames, then fit the components to them as part of the same undo step.
    private func apply(_ frames: [CGRect]) {
        let mark = skin.undoMark
        skin.setQLinkFrames(frames, for: tab)
        if autoFit, let fresh = skin.currentTab, fresh.id == tab.id { model.fitPageToSlots() }
        skin.collapseUndo(since: mark)
    }
}
