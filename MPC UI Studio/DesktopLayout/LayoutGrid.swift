//
//  LayoutGrid.swift
//  MPC UI Studio
//
//  The desktop layout editor's grid and its cells.
//

import AppKit
import SwiftUI

// MARK: - Grid

struct LayoutGrid: View {
    let layout: LayoutDocument

    private static let columnX: [CGFloat] = [23, 343, 663, 983]
    private static let rowY: [CGFloat] = [45, 196, 346, 497]
    private static let slotSize = CGSize(width: 278, height: 107)

    var body: some View {
        let style = layout.style
        GeometryReader { proxy in
            let scale = min(proxy.size.width / MPCScreen.tabArea.width, proxy.size.height / MPCScreen.tabArea.height)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(ARGB.color(style.background))
                    .frame(width: MPCScreen.tabArea.width * scale, height: MPCScreen.tabArea.height * scale)
                    .shadow(color: .black.opacity(0.35), radius: 12, y: 5)

                qlinkGroups(scale: scale)

                if let page = layout.page {
                    ForEach(0..<LayoutDocument.slotCount, id: \.self) { slot in
                        let row = slot / 4, col = slot % 4
                        LayoutCell(layout: layout, page: page, slot: slot, scale: scale)
                            .frame(width: Self.slotSize.width * scale, height: Self.slotSize.height * scale)
                            .offset(x: Self.columnX[col] * scale, y: Self.rowY[row] * scale)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
    }

    /// The rectangles the MPC draws around each Q-Link group of four.
    private func qlinkGroups(scale: CGFloat) -> some View {
        let byRow = layout.qlinkGroupsByRow
        return ZStack(alignment: .topLeading) {
            ForEach(0..<4, id: \.self) { i in
                let rect = byRow
                    ? CGRect(x: 13, y: Self.rowY[i] - 10, width: 1254, height: 127)
                    : CGRect(x: Self.columnX[i] - 10, y: 35, width: 298, height: 579)
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.orange.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                    .frame(width: rect.width * scale, height: rect.height * scale)
                    .offset(x: rect.minX * scale, y: rect.minY * scale)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Cell

struct LayoutCell: View {
    let layout: LayoutDocument
    let page: LayoutPage
    let slot: Int
    let scale: CGFloat

    var body: some View {
        let control = page.controls[slot]
        let style = layout.style
        let selected = layout.selectedSlot == slot
        let problem = layout.radioProblem(for: control, page: page.index, slot: slot)
        let accent = ARGB.color(style.accent)

        ZStack {
            RoundedRectangle(cornerRadius: 10 * scale)
                .fill(control.widget == .empty ? Color.white.opacity(0.03) : Color.white.opacity(0.07))
            if control.widget == .empty {
                RoundedRectangle(cornerRadius: 10 * scale)
                    .strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                Image(systemName: "plus").font(.system(size: 22 * scale)).foregroundStyle(.white.opacity(0.35))
            } else {
                content(control, style: style, accent: accent)
            }
            if problem != nil {
                RoundedRectangle(cornerRadius: 10 * scale).strokeBorder(Color.red, lineWidth: 2)
                VStack { HStack { Spacer(); Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }; Spacer() }.padding(6)
            }
            RoundedRectangle(cornerRadius: 10 * scale)
                .strokeBorder(Color.accentColor, lineWidth: selected ? 3 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { layout.selectedSlot = slot }
        .draggable("slot:\(slot)")
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first, text.hasPrefix("slot:"), let from = Int(text.dropFirst(5)) else { return false }
            layout.swapSlots(page: page.index, from, slot)
            return true
        }
    }

    @ViewBuilder
    private func content(_ control: LayoutControl, style: LayoutDocument.Style, accent: Color) -> some View {
        let text = ARGB.color(style.text), muted = ARGB.color(style.muted)
        let size = max(9, 20 * scale)
        VStack(spacing: 2 * scale) {
            Text(control.widget == .text ? control.text.uppercased() : control.param.uppercased())
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(control.widget == .text ? text : muted)
                .lineLimit(1)
            switch control.widget {
            case .knob:
                Canvas { ctx, canvas in
                    let r = min(canvas.width, canvas.height) / 2 - 4
                    let c = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                    let track = Path { $0.addArc(center: c, radius: r, startAngle: .degrees(135), endAngle: .degrees(405), clockwise: false) }
                    let value = Path { $0.addArc(center: c, radius: r, startAngle: .degrees(135), endAngle: .degrees(135 + 270 * 0.62), clockwise: false) }
                    ctx.stroke(track, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: max(3, r * 0.18), lineCap: .round))
                    ctx.stroke(value, with: .color(accent), style: StrokeStyle(lineWidth: max(3, r * 0.18), lineCap: .round))
                }
                .frame(height: 52 * scale)
                if control.overlay == "menu" {
                    Text("MENU").font(.system(size: max(8, 14 * scale), weight: .bold)).foregroundStyle(muted)
                }
            case .fader, .slider:
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.16)).frame(height: 8 * scale)
                    Capsule().fill(accent).frame(width: 90 * scale, height: 8 * scale)
                }
                .padding(.horizontal, 18 * scale)
            case .switch:
                switchPreview(control, accent: accent, text: text)
            default:
                EmptyView()
            }
        }
        .padding(6 * scale)
    }

    /// Segment buttons for choice parameters (captions are the plugin's own choice labels),
    /// or a toggle for a bool.
    @ViewBuilder
    private func switchPreview(_ control: LayoutControl, accent: Color, text: Color) -> some View {
        if let p = layout.params.parameter(named: control.param), p.isChoice {
            let labels = p.choices.prefix(4)
            HStack(spacing: 2) {
                ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                    Text(label)
                        .font(.system(size: max(8, 18 * scale), weight: .bold))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(i == 0 ? Color.black.opacity(0.85) : text)
                        .frame(maxWidth: .infinity, minHeight: 34 * scale)
                        .background(i == 0 ? accent : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5 * scale))
                }
            }
            .padding(.horizontal, 10 * scale)
        } else {
            Capsule().fill(accent).frame(width: 70 * scale, height: 30 * scale)
                .overlay(Circle().fill(.white).frame(width: 22 * scale).offset(x: 18 * scale))
        }
    }
}
