//
//  NodeGeometrySection.swift
//  MPC UI Studio
//
//  The Inspector's Geometry box for one widget: position, size, slot fitting and scaling with artwork.
//

import SwiftUI

struct NodeGeometrySection: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    @State private var showScale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            box
            fitComponentButton
        }
    }

    private var box: some View {
        SectionBox("Geometry") {
            if skin.canMove(node) {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow { numberField("X", node.rect.minX) { move(x: $0) }; numberField("Y", node.rect.minY) { move(y: $0) } }
                    GridRow { numberField("W", node.rect.width) { resize(w: $0) }; numberField("H", node.rect.height) { resize(h: $0) } }
                }
                HStack {
                    Button("Snap to slot") { skin.setRect(id: node.id, to: nearestSlot()) }
                        .help("Move and size this control to its slot (or the block of slots it covers) on the 4 × 4 grid")
                    Button("Fit in slot") { model.scale(node, toFit: nearestSlot(), within: skin.currentTab?.row(containing: node.rect)) }
                        .disabled(!model.canScale(node))
                        .help("Scale the control and its artwork evenly to fit the nearest slot, centred")
                    Button("Fill screen") { skin.setRect(id: node.id, to: MPCScreen.tabArea) }
                        .help("Cover the whole 1280 × 628 page")
                }
                .controlSize(.small)
                if model.canScale(node) {
                    Button { showScale = true } label: { Label("Scale with artwork…", systemImage: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(.bordered)
                        .help("Resizes the widget and redraws its pictures at the new size. Changing W and H above only changes the box.")
                        .popover(isPresented: $showScale, arrowEdge: .leading) {
                            ScalePopover(skin: skin, node: node, dismiss: { showScale = false })
                        }
                }
            } else {
                Text("\(node.boundsKind) bounds — position is not edited here so the MPC's layout stays intact.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Fit the whole component this node belongs to (all its entries, and what is inside it) into the nearest slot.
    /// Works from any part, so selecting a component's focus frame is enough.
    @ViewBuilder
    private var fitComponentButton: some View {
        if let top = skin.topLevelNode(of: node), skin.isEditable {
            let count = 1 + skin.companions(of: top).count
            Button {
                model.fitGroupToSlot(containing: node)
            } label: {
                Label(count > 1 ? "Fit component (\(count) entries) to slot" : "Fit component to slot", systemImage: "rectangle.center.inset.filled")
            }
            .buttonStyle(.bordered)
            .help("Shrink the whole component to its slot (or the block of slots it covers) if it is larger, then centre it there")
        }
    }

    /// The slot area the widget covers (one slot or a block of them), else the slot nearest its top-left corner.
    private func nearestSlot() -> CGRect {
        if let limit = SlotGrid.limit(for: node.rect, groups: skin.currentTab?.qlinkBounds ?? []) { return limit }
        let x = QLinks.slotX.min { abs($0 - node.rect.minX) < abs($1 - node.rect.minX) } ?? QLinks.slotX[0]
        let y = QLinks.slotY.min { abs($0 - node.rect.minY) < abs($1 - node.rect.minY) } ?? QLinks.slotY[0]
        return CGRect(x: x, y: y, width: 278, height: 107)
    }

    private func numberField(_ title: String, _ value: CGFloat, set: @escaping (CGFloat) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 14)
            TextField(title, value: Binding(get: { Double(value) }, set: { set(CGFloat($0)) }),
                      format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
        }
    }

    private func move(x: CGFloat? = nil, y: CGFloat? = nil) {
        var r = node.rect
        if let x { r.origin.x = x }
        if let y { r.origin.y = y }
        skin.setRect(id: node.id, to: r)
    }

    private func resize(w: CGFloat? = nil, h: CGFloat? = nil) {
        var r = node.rect
        if let w { r.size.width = max(1, w) }
        if let h { r.size.height = max(1, h) }
        skin.setRect(id: node.id, to: r)
    }
}
