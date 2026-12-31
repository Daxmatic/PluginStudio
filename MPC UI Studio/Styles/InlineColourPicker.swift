//
//  InlineColourPicker.swift
//  MPC UI Studio
//
//  A colour picker that sits in the panel instead of floating over it: a saturation/brightness square,
//  a hue bar and a hex field.
//

import SwiftUI

struct InlineColourPicker: View {
    @Binding var colour: RGBA
    var supportsOpacity = true
    @State private var hue = 0.0
    @State private var saturation = 0.0
    @State private var brightness = 0.0
    @State private var alpha = 1.0
    @State private var hexText = ""

    var body: some View {
        VStack(spacing: 8) {
            SquareField(hue: hue, saturation: $saturation, brightness: $brightness)
                .frame(height: 120)
            HueBar(hue: $hue).frame(height: 16)
            if supportsOpacity {
                HStack {
                    Text("Opacity").font(.caption)
                    Slider(value: $alpha, in: 0...1)
                    Text(alpha, format: .percent.precision(.fractionLength(0))).font(.caption).monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
            }
            HStack {
                Text("Hex").font(.caption)
                TextField("rrggbb", text: $hexText)
                    .textFieldStyle(.roundedBorder).font(.system(.caption, design: .monospaced))
                    .onSubmit(commitHex)
            }
        }
        .onAppear(perform: load)
        .onChange(of: colour) { _, new in if new.argbString != current.argbString { load() } }
        .onChange(of: hue) { push() }
        .onChange(of: saturation) { push() }
        .onChange(of: brightness) { push() }
        .onChange(of: alpha) { push() }
    }

    private var current: RGBA { RGBA(h: hue, s: saturation, b: brightness).withAlpha(alpha) }

    private func load() {
        let value = colour.hsb
        // A grey has no hue of its own: keep the one the user was on.
        if value.s > 0 && value.b > 0 { hue = value.h }
        saturation = value.s
        brightness = value.b
        alpha = colour.a
        hexText = colour.hex
    }

    private func push() {
        let new = current
        guard new.argbString != colour.argbString else { return }
        colour = new
        hexText = new.hex
    }

    private func commitHex() {
        let text = hexText.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        guard text.count == 6, let value = UInt32(text, radix: 16) else { hexText = colour.hex; return }
        colour = RGBA(value, alpha: colour.a)
    }
}

private struct SquareField: View {
    let hue: Double
    @Binding var saturation: Double
    @Binding var brightness: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(hue: hue, saturation: 1, brightness: 1)
                LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                Circle().strokeBorder(.white, lineWidth: 2).background(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 1))
                    .frame(width: 12, height: 12)
                    .position(x: saturation * proxy.size.width, y: (1 - brightness) * proxy.size.height)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                saturation = min(1, max(0, drag.location.x / max(1, proxy.size.width)))
                brightness = 1 - min(1, max(0, drag.location.y / max(1, proxy.size.height)))
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Saturation and brightness")
    }
}

private struct HueBar: View {
    @Binding var hue: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                LinearGradient(colors: (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) },
                               startPoint: .leading, endPoint: .trailing)
                    .clipShape(Capsule())
                Circle().strokeBorder(.white, lineWidth: 2).background(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 1))
                    .frame(width: 14, height: 14)
                    .offset(x: hue * (proxy.size.width - 14))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                hue = min(1, max(0, (drag.location.x - 7) / max(1, proxy.size.width - 14)))
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Hue")
    }
}
