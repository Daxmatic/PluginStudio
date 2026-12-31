//
//  PanelResizeHandle.swift
//  MPC UI Studio
//
//  The edge between two panels: a visible grip you drag sideways to make the panel to its left wider, so long
//  names fit. Double-click puts the panel back at its normal width.
//

import AppKit
import SwiftUI

struct PanelResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let normal: Double

    @State private var startWidth: Double?
    @State private var hovering = false

    var body: some View {
        ZStack {
            Rectangle().fill(hovering || startWidth != nil ? Color.accentColor.opacity(0.18) : Color.clear)
            Rectangle().fill(.separator).frame(width: 1)
            // The grip: three dots, so the edge looks draggable before you touch it.
            VStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(hovering || startWidth != nil ? Color.accentColor : Color.secondary.opacity(0.7)).frame(width: 3, height: 3)
                }
            }
            .padding(.vertical, 6).padding(.horizontal, 2)
            .background(.background, in: Capsule())
            .overlay(Capsule().strokeBorder(.separator))
        }
        .frame(width: 10)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let start = startWidth ?? width
                    startWidth = start
                    width = min(max(start + drag.translation.width, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in startWidth = nil })
        .onTapGesture(count: 2) { width = normal }
        .help("Drag to resize the panel and read long names. Double-click to reset.")
        .accessibilityLabel("Resize panel")
        .accessibilityValue("\(Int(width)) points wide")
        .accessibilityAdjustableAction { direction in
            let step = 20.0
            width = min(max(width + (direction == .increment ? step : -step), range.lowerBound), range.upperBound)
        }
    }
}
