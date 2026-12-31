//
//  EnvelopeShape.swift
//  MPC UI Studio
//
//  The outline of an ADSR curve in a unit square (x right, y down), shared by the canvas, the library preview and
//  the tests. Each stage value is 0...1: attack, decay and release are times, sustain is a level.
//

import CoreGraphics
import Foundation

nonisolated enum EnvelopeShape {

    /// The widget's stage handle keys, in the order the SDK writes them.
    static let adsrKeys = ["attackHandle", "decayHandle", "sustainHandle", "releaseHandle"]

    /// What a stage shows before a parameter value is known.
    static let sample: [Double] = [0.3, 0.4, 0.6, 0.5]

    /// Corner points of the curve from the left edge to the right edge. Stage times take up to a quarter of the width
    /// each; the held sustain takes a fixed fifth.
    static func adsrPoints(attack: Double, decay: Double, sustain: Double, release: Double) -> [CGPoint] {
        func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
        let a = clamp(attack) * 0.25, d = clamp(decay) * 0.25, r = clamp(release) * 0.25
        let level = 1 - clamp(sustain)
        let x1 = a, x2 = x1 + d, x3 = x2 + 0.2, x4 = x3 + r
        return [CGPoint(x: 0, y: 1), CGPoint(x: x1, y: 0), CGPoint(x: x2, y: level),
                CGPoint(x: x3, y: level), CGPoint(x: x4, y: 1)]
    }

    /// The curve scaled into `rect`, inset a little so the line and the handles are not cut off.
    static func adsrPoints(in rect: CGRect, values: [Double], inset: CGFloat = 8) -> [CGPoint] {
        let v = values.count >= 4 ? values : sample
        let inner = rect.insetBy(dx: inset, dy: inset)
        let unit = adsrPoints(attack: v[0], decay: v[1], sustain: v[2], release: v[3])
        // Stretch to the full width so the curve always uses the whole widget.
        let width = max(unit.map(\.x).max() ?? 1, 0.01)
        return unit.map { CGPoint(x: inner.minX + $0.x / width * inner.width, y: inner.minY + $0.y * inner.height) }
    }
}
