//
//  PlayOverlayView.swift
//  MPC UI Studio
//
//  A stand-in for the MPC's knob and menu overlays, shown in Play mode after a
//  double-click on a control that opens one.  It is a mock: the real overlay is
//  drawn by the MPC, so look and drag feel will differ.  Click outside to close,
//  as the real overlay does when it loses focus.
//

import SwiftUI

struct PlayOverlayView: View {
    let overlay: PlayOverlay
    let play: PlayState
    let params: ParameterTable
    let size: CGSize

    @State private var dragStart: Double?

    private var parameter: PluginParameter? { params.parameter(at: overlay.parameter) }
    private var value: Double { play.value(for: overlay.parameter, params: params) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .contentShape(Rectangle())
                .onTapGesture { play.overlay = nil }
            card
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .bottom) {
            Text("Mock overlay — the MPC draws the real one. Click outside to close.")
                .font(.caption).foregroundStyle(.white.opacity(0.7)).padding(10)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var card: some View {
        switch overlay.kind {
        case .knob: knobCard
        case .menu: menuCard
        }
    }

    private var title: String { parameter?.name ?? "Parameter \(overlay.parameter)" }

    private var knobCard: some View {
        VStack(spacing: 14) {
            Text(title.uppercased()).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
            ZStack {
                ZStack {
                    Circle().trim(from: 0.125, to: 0.875)
                        .stroke(.white.opacity(0.2), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    Circle().trim(from: 0.125, to: 0.125 + 0.75 * max(0.001, value))
                        .stroke(Color(red: 0.91, green: 0.12, blue: 0.25), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                }
                .rotationEffect(.degrees(90))
                Text(PlayState.displayText(value: value, parameter: parameter))
                    .font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 220, height: 220)
            Text("Drag up or down").font(.callout).foregroundStyle(.white.opacity(0.6))
        }
        .padding(28)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.12)))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let start = dragStart ?? value
                    dragStart = start
                    play.set(PlayState.dragged(from: start, dy: drag.translation.height), for: overlay.parameter)
                }
                .onEnded { _ in dragStart = nil }
        )
    }

    private var menuCard: some View {
        let choices = parameter?.choices ?? []
        let selected = choices.isEmpty ? 0 : min(choices.count - 1, Int((value * Double(choices.count - 1)).rounded()))
        return VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                .padding(.bottom, 6)
            if choices.isEmpty {
                Text("This parameter has no choices in params data.").foregroundStyle(.white.opacity(0.7))
            }
            ForEach(Array(choices.enumerated()), id: \.offset) { i, name in
                Button {
                    play.set(choices.count > 1 ? Double(i) / Double(choices.count - 1) : 0, for: overlay.parameter)
                    play.overlay = nil
                } label: {
                    Text(name)
                        .font(.system(size: 30, weight: i == selected ? .bold : .regular))
                        .foregroundStyle(i == selected ? Color.black : Color.white)
                        .frame(width: 360, alignment: .leading)
                        .padding(.vertical, 6).padding(.horizontal, 14)
                        .background(RoundedRectangle(cornerRadius: 8).fill(i == selected ? Color.white : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.12)))
    }
}
