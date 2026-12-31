//
//  QLinkFramesSection.swift
//  MPC UI Studio
//
//  The dashed orange focus frames of a page: one per row or column of Q-Links. Their position and length
//  can be typed here, and the page's components are fitted to the new frames straight away.
//

import AppKit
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
                Text("Drag an area on the page to move it, or its handles to resize it. With several selected, the handles stretch them all together. The arrow keys nudge the selected area. Or type the numbers here.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(frames.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        Button { select(i) } label: {
                            Text("Area \(i + 1)")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(skin.frameSelection.contains(i) ? Color.yellow : Color.clear, in: Capsule())
                                .foregroundStyle(skin.frameSelection.contains(i) ? Color.black : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .help("Select this area on the page. Shift-click adds more, and selected areas move together")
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
                if frames.count > 1 {
                    HStack {
                        Button("Select all") { skin.frameSelection = Set(frames.indices) }
                        Button("Same size") { matchSizes(frames) }
                            .disabled(skin.frameSelection.count < 2)
                            .help("Give the selected areas the size of the first one")
                    }
                    .controlSize(.small)
                }
                Toggle("Fit components to the frames", isOn: $autoFit)
                    .toggleStyle(.checkbox).font(.caption)
                    .help("After a frame changes, move and shrink the page's components so each one lies inside its frame")
                Picker("Layout", selection: Binding<LayoutPreset?>(
                    get: { LayoutPreset.matching(tab.qlinkBounds) },
                    set: { preset in
                        guard let preset else { return }
                        apply(preset.frames)
                        skin.frameSelection = []
                    })) {
                    if LayoutPreset.matching(tab.qlinkBounds) == nil {
                        Text("Custom").tag(LayoutPreset?.none)
                    }
                    ForEach(LayoutPreset.allCases) { Text($0.title).tag(Optional($0)) }
                }
                .help("Ready-made Q-Link areas for the page; with Fit on, the components move into them")
                HStack {
                    Button("Fit now") { model.fitPageToSlots() }
                        .help("Fit the page's components into the current frames")
                    Button("Rebuild on all pages") { _ = model.rebuildQLinkAreasOnAllPages() }
                        .help("Rebuild the rectangles of every page and fit its components to them (one undo step)")
                    Button("Add area", action: addArea)
                        .disabled(frames.count >= QLinks.maxAreas)
                        .help("One more area, around the next \(rows ? "row" : "column") (at most \(QLinks.maxAreas), one per bank of four knobs)")
                    Button("Remove last area") { apply(Array(frames.dropLast())) }
                        .disabled(frames.isEmpty)
                    Button("Rebuild rectangles") {
                        apply(QLinks.areasMatchingLayout(tab, rows: rows, keeping: tab.qlinkBounds))
                        skin.frameSelection = []
                    }
                    .help("Replace the areas with equal frames, one per \(rows ? "row" : "column") that has controls in it, as long as the longest area is now")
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
            Stepper(title, value: value, in: 0...1280, step: 5)
                .labelsHidden()
                .help("Up or down by 5 px")
        }
    }

    /// Click selects one area; Shift-click adds or removes it.
    private func select(_ index: Int) {
        if NSEvent.modifierFlags.contains(.shift) || NSEvent.modifierFlags.contains(.command) {
            if skin.frameSelection.contains(index) { skin.frameSelection.remove(index) } else { skin.frameSelection.insert(index) }
        } else {
            skin.frameSelection = [index]
        }
    }

    private func matchSizes(_ frames: [CGRect]) {
        guard let first = skin.frameSelection.sorted().first, frames.indices.contains(first) else { return }
        var copy = frames
        for i in skin.frameSelection where copy.indices.contains(i) { copy[i].size = frames[first].size }
        apply(copy)
    }

    private func addArea() {
        var frames = tab.qlinkBounds
        guard frames.count < QLinks.maxAreas else { return }
        frames.append(QLinks.newArea(index: frames.count, rows: rows))
        apply(frames)
        skin.frameSelection = [frames.count - 1]
    }

    /// Write the frames, then fit the components to them as part of the same undo step.
    private func apply(_ frames: [CGRect]) {
        let mark = skin.undoMark
        skin.setQLinkFrames(frames, for: tab)
        if autoFit, let fresh = skin.currentTab, fresh.id == tab.id { model.fitPageToSlots() }
        skin.collapseUndo(since: mark)
    }
}
