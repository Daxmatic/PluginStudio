//
//  AssetRenderer.swift
//  MPC UI Studio
//
//  Draws every library control with Core Graphics: film-strip knobs, fader
//  thumbs and grooves, lamp buttons, radio segments, panels and page
//  backgrounds.  Everything is generated from a Theme, so a plugin can be
//  recoloured by regenerating, with no artwork to redraw.
//
//  Film strips follow the MPC's convention: one PNG, frames stacked
//  vertically, frame 0 at the top.
//

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum KnobStyle: String, CaseIterable, Identifiable, Sendable {
    case arc, cap, ring, dial, flat
    var id: String { rawValue }
    var title: String {
        switch self {
        case .arc: "Arc"
        case .cap: "Chunky Cap"
        case .ring: "Halo Ring"
        case .dial: "Knurled Dial"
        case .flat: "Flat"
        }
    }
}

nonisolated enum SegmentPosition: Sendable { case single, left, middle, right }

nonisolated enum AssetRenderer {

    // MARK: Context + encoding

    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func makeContext(width: Int, height: Int) -> CGContext? {
        let ctx = CGContext(data: nil, width: max(1, width), height: max(1, height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.setAllowsAntialiasing(true)
        ctx?.setShouldAntialias(true)
        ctx?.interpolationQuality = .high
        return ctx
    }

    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// Render an image by drawing into a fresh transparent bitmap.
    static func render(width: Int, height: Int, _ draw: (CGContext) -> Void) -> CGImage? {
        guard let ctx = makeContext(width: width, height: height) else { return nil }
        draw(ctx)
        return ctx.makeImage()
    }

    // MARK: Drawing helpers

    private static func rad(_ degrees: Double) -> CGFloat { CGFloat(degrees * .pi / 180) }

    static func linearGradient(_ top: RGBA, _ bottom: RGBA) -> CGGradient? {
        CGGradient(colorsSpace: colorSpace, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])
    }

    private static func roundedPath(_ rect: CGRect, radii: (tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat)) -> CGPath {
        // y-up coordinates: "top" is maxY.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + radii.bl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radii.br, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + radii.br), radius: radii.br)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radii.tr))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - radii.tr, y: rect.maxY), radius: radii.tr)
        path.addLine(to: CGPoint(x: rect.minX + radii.tl, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - radii.tl), radius: radii.tl)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radii.bl))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + radii.bl, y: rect.minY), radius: radii.bl)
        path.closeSubpath()
        return path
    }

    static func uniformRounded(_ rect: CGRect, _ r: CGFloat) -> CGPath {
        roundedPath(rect, radii: (r, r, r, r))
    }

    /// Draw centred text with CoreText.
    static func drawText(_ ctx: CGContext, _ text: String, in rect: CGRect, size: CGFloat,
                         colour: RGBA, weight: String = "HelveticaNeue-Bold", leftAligned: Bool = false) {
        let font = CTFontCreateWithName(weight as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour.cgColor
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        let x = leftAligned ? rect.minX : rect.midX - bounds.width / 2 - bounds.minX
        let y = rect.midY - bounds.height / 2 - bounds.minY
        ctx.saveGState()
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - Knobs

    /// A vertical film strip: `frames` frames of `size` × `size`, frame 0 at the top.
    static func knobStrip(theme: Theme, style: KnobStyle, size: Int, frames: Int, bipolar: Bool) -> CGImage? {
        let s = CGFloat(size)
        return render(width: size, height: size * frames) { ctx in
            for frame in 0..<frames {
                let t = frames > 1 ? Double(frame) / Double(frames - 1) : 0
                ctx.saveGState()
                // CoreGraphics is y-up, so frame 0 sits at the top of the bitmap.
                ctx.translateBy(x: 0, y: CGFloat(frames - 1 - frame) * s)
                drawKnob(ctx, theme: theme, style: style, size: s, t: t, bipolar: bipolar)
                ctx.restoreGState()
            }
        }
    }

    /// One knob frame, for previews and still images.
    static func knobFrame(theme: Theme, style: KnobStyle, size: Int, t: Double, bipolar: Bool) -> CGImage? {
        render(width: size, height: size) { drawKnob($0, theme: theme, style: style, size: CGFloat(size), t: t, bipolar: bipolar) }
    }

    /// Sweep runs from 7:30 clockwise to 4:30 (270°).
    private static func angle(_ t: Double) -> CGFloat { rad(225 - 270 * t) }

    private static func drawKnob(_ ctx: CGContext, theme: Theme, style: KnobStyle, size s: CGFloat, t: Double, bipolar: Bool) {
        let c = CGPoint(x: s / 2, y: s / 2)
        let outer = s / 2 - s * 0.035
        let start = rad(225), end = rad(-45)
        let current = angle(t)

        func strokeArc(radius: CGFloat, from: CGFloat, to: CGFloat, clockwise: Bool, width: CGFloat, colour: RGBA) {
            ctx.saveGState()
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            ctx.setStrokeColor(colour.cgColor)
            ctx.addArc(center: c, radius: radius, startAngle: from, endAngle: to, clockwise: clockwise)
            ctx.strokePath()
            ctx.restoreGState()
        }

        func valueArc(radius: CGFloat, width: CGFloat) {
            if bipolar {
                guard abs(t - 0.5) > 0.004 else { return }
                strokeArc(radius: radius, from: rad(90), to: current, clockwise: t > 0.5, width: width, colour: theme.accent)
            } else {
                guard t > 0.004 else { return }
                strokeArc(radius: radius, from: start, to: current, clockwise: true, width: width, colour: theme.accent)
            }
        }

        func cap(radius: CGFloat, pointerColour: RGBA, pointerWidth: CGFloat, inner: CGFloat, reach: CGFloat) {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.025), blur: s * 0.05, color: theme.shadow.cgColor)
            ctx.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            ctx.setFillColor(theme.capBottom.cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            // Face: top-lit gradient.
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            ctx.clip()
            if let g = linearGradient(theme.capTop, theme.capBottom) {
                ctx.drawLinearGradient(g, start: CGPoint(x: c.x, y: c.y + radius), end: CGPoint(x: c.x, y: c.y - radius), options: [])
            }
            ctx.restoreGState()

            ctx.setStrokeColor(theme.capEdge.cgColor)
            ctx.setLineWidth(max(1, s * 0.012) * theme.outline)
            ctx.strokeEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2).insetBy(dx: 0.5, dy: 0.5))

            // Pointer.
            let dx = cos(current), dy = sin(current)
            ctx.setStrokeColor(pointerColour.cgColor)
            ctx.setLineWidth(pointerWidth)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: c.x + dx * radius * inner, y: c.y + dy * radius * inner))
            ctx.addLine(to: CGPoint(x: c.x + dx * radius * reach, y: c.y + dy * radius * reach))
            ctx.strokePath()
        }

        switch style {
        case .arc:
            let lw = s * 0.075
            let ar = outer - lw / 2
            strokeArc(radius: ar, from: start, to: end, clockwise: true, width: lw, colour: theme.track)
            valueArc(radius: ar, width: lw)
            cap(radius: ar - lw * 1.7, pointerColour: theme.pointer, pointerWidth: s * 0.055, inner: 0.28, reach: 0.82)

        case .flat:
            // A thick arc, a gap, and a plain dark cap with a white pointer (the Flat themes).
            let lw = s * 0.095
            let ar = outer - lw / 2
            strokeArc(radius: ar, from: start, to: end, clockwise: true, width: lw, colour: theme.track)
            valueArc(radius: ar, width: lw)
            cap(radius: ar - lw * 1.55, pointerColour: theme.pointer, pointerWidth: s * 0.045, inner: 0.12, reach: 0.8)

        case .cap:
            // Dotted scale around a big, chunky cap with an accent notch.
            let dots = 21
            let dotRadius = outer - s * 0.03
            for i in 0..<dots {
                let u = Double(i) / Double(dots - 1)
                let lit = bipolar ? (u >= min(0.5, t) - 0.001 && u <= max(0.5, t) + 0.001) : u <= t + 0.001
                let a = angle(u)
                let r = s * (i % 5 == 0 ? 0.026 : 0.017)
                ctx.setFillColor((lit ? theme.accent : theme.track).cgColor)
                ctx.fillEllipse(in: CGRect(x: c.x + cos(a) * dotRadius - r, y: c.y + sin(a) * dotRadius - r, width: r * 2, height: r * 2))
            }
            cap(radius: outer - s * 0.14, pointerColour: theme.accent, pointerWidth: s * 0.075, inner: 0.52, reach: 0.9)

        case .ring:
            // Minimal: a thick ring with a bead at the value.
            let lw = s * 0.12
            let ar = outer - lw / 2
            strokeArc(radius: ar, from: start, to: end, clockwise: true, width: lw, colour: theme.track)
            valueArc(radius: ar, width: lw)
            let bead = lw * 0.62
            let bx = c.x + cos(current) * ar, by = c.y + sin(current) * ar
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: theme.shadow.cgColor)
            ctx.setFillColor(theme.text.cgColor)
            ctx.fillEllipse(in: CGRect(x: bx - bead, y: by - bead, width: bead * 2, height: bead * 2))
            ctx.restoreGState()

        case .dial:
            // Tick scale + knurled cap + accent marker.
            let ticks = 11
            for i in 0..<ticks {
                let u = Double(i) / Double(ticks - 1)
                let lit = bipolar ? (u >= min(0.5, t) - 0.001 && u <= max(0.5, t) + 0.001) : u <= t + 0.001
                let a = angle(u)
                let r0 = outer - s * 0.1, r1 = outer
                ctx.setStrokeColor((lit ? theme.accent : theme.track).cgColor)
                ctx.setLineWidth(s * 0.028)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                ctx.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                ctx.strokePath()
            }
            let capR = outer - s * 0.17
            cap(radius: capR, pointerColour: theme.accent, pointerWidth: s * 0.05, inner: 0.55, reach: 0.93)
            // Knurling on the rim.
            ctx.setStrokeColor(theme.capEdge.withAlpha(0.35).cgColor)
            ctx.setLineWidth(max(1, s * 0.008) * theme.outline)
            for i in 0..<48 {
                let a = rad(Double(i) * 7.5)
                ctx.move(to: CGPoint(x: c.x + cos(a) * capR * 0.94, y: c.y + sin(a) * capR * 0.94))
                ctx.addLine(to: CGPoint(x: c.x + cos(a) * capR, y: c.y + sin(a) * capR))
            }
            ctx.strokePath()
        }
    }

    // MARK: - Faders

    /// The sliding cap of a fader, with grip lines and an accent index.
    static func faderThumb(theme: Theme, size: CGSize, vertical: Bool) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
            let r = min(rect.width, rect.height) * 0.22
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: theme.shadow.cgColor)
            ctx.addPath(uniformRounded(rect, r))
            ctx.setFillColor(theme.capBottom.cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(uniformRounded(rect, r))
            ctx.clip()
            if let g = linearGradient(theme.capTop, theme.capBottom) {
                ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
            }
            ctx.restoreGState()
            ctx.addPath(uniformRounded(rect, r))
            ctx.setStrokeColor(theme.capEdge.cgColor)
            ctx.setLineWidth(1 * theme.outline)
            ctx.strokePath()

            // Index line across the centre, grip lines either side.
            ctx.setLineCap(.round)
            if vertical {
                ctx.setStrokeColor(theme.accent.cgColor); ctx.setLineWidth(3)
                ctx.move(to: CGPoint(x: rect.minX + 8, y: rect.midY)); ctx.addLine(to: CGPoint(x: rect.maxX - 8, y: rect.midY)); ctx.strokePath()
                ctx.setStrokeColor(theme.capEdge.withAlpha(0.35).cgColor); ctx.setLineWidth(1.5 * theme.outline)
                for dy in [-7.0, 7.0] {
                    ctx.move(to: CGPoint(x: rect.minX + 10, y: rect.midY + dy)); ctx.addLine(to: CGPoint(x: rect.maxX - 10, y: rect.midY + dy)); ctx.strokePath()
                }
            } else {
                ctx.setStrokeColor(theme.accent.cgColor); ctx.setLineWidth(3)
                ctx.move(to: CGPoint(x: rect.midX, y: rect.minY + 8)); ctx.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 8)); ctx.strokePath()
                ctx.setStrokeColor(theme.capEdge.withAlpha(0.35).cgColor); ctx.setLineWidth(1.5 * theme.outline)
                for dx in [-7.0, 7.0] {
                    ctx.move(to: CGPoint(x: rect.midX + dx, y: rect.minY + 10)); ctx.addLine(to: CGPoint(x: rect.midX + dx, y: rect.maxY - 10)); ctx.strokePath()
                }
            }
        }
    }

    /// The groove a fader runs in, with end caps and a scale.
    static func faderGroove(theme: Theme, size: CGSize, vertical: Bool) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let thickness: CGFloat = 12
            let groove = vertical
                ? CGRect(x: size.width / 2 - thickness / 2, y: 6, width: thickness, height: size.height - 12)
                : CGRect(x: 6, y: size.height / 2 - thickness / 2, width: size.width - 12, height: thickness)
            ctx.addPath(uniformRounded(groove, thickness / 2))
            ctx.setFillColor(theme.track.cgColor)
            ctx.fillPath()
            // Inner shade.
            ctx.addPath(uniformRounded(groove.insetBy(dx: 1, dy: 1), thickness / 2 - 1))
            ctx.setStrokeColor(theme.shadow.withAlpha(theme.isDark ? 0.5 : 0.18).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
            // Scale ticks to the side.
            ctx.setStrokeColor(theme.textMuted.withAlpha(0.6).cgColor)
            ctx.setLineWidth(1.5)
            let ticks = 11
            for i in 0..<ticks {
                let u = CGFloat(i) / CGFloat(ticks - 1)
                let long: CGFloat = i % 5 == 0 ? 9 : 5
                if vertical {
                    let y = 6 + u * (size.height - 12)
                    ctx.move(to: CGPoint(x: size.width / 2 + thickness / 2 + 6, y: y)); ctx.addLine(to: CGPoint(x: size.width / 2 + thickness / 2 + 6 + long, y: y))
                } else {
                    let x = 6 + u * (size.width - 12)
                    ctx.move(to: CGPoint(x: x, y: size.height / 2 + thickness / 2 + 6)); ctx.addLine(to: CGPoint(x: x, y: size.height / 2 + thickness / 2 + 6 + long))
                }
            }
            ctx.strokePath()
        }
    }

    // MARK: - Buttons

    /// A lamp-style toggle: pill with an LED, and an optional short caption.
    static func lampButton(theme: Theme, size: CGSize, on: Bool, caption: String?) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            let r = rect.height / 2
            ctx.addPath(uniformRounded(rect, r))
            ctx.setFillColor((on ? theme.accent.mixed(with: theme.page, 0.0) : theme.panel).cgColor)
            ctx.fillPath()
            ctx.addPath(uniformRounded(rect, r))
            ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
            ctx.setLineWidth(2 * theme.outline)
            ctx.strokePath()

            // LED
            let led = rect.height * 0.28
            let ledCenter = CGPoint(x: rect.minX + r, y: rect.midY)
            if on {
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: led * 1.4, color: theme.accent.withAlpha(0.9).cgColor)
                ctx.setFillColor(readable(on: theme.accent, theme: theme).cgColor)
                ctx.fillEllipse(in: CGRect(x: ledCenter.x - led / 2, y: ledCenter.y - led / 2, width: led, height: led))
                ctx.restoreGState()
            } else {
                ctx.setFillColor(theme.track.cgColor)
                ctx.fillEllipse(in: CGRect(x: ledCenter.x - led / 2, y: ledCenter.y - led / 2, width: led, height: led))
            }
            if let caption, !caption.isEmpty {
                let textRect = CGRect(x: ledCenter.x + led, y: rect.minY, width: rect.maxX - ledCenter.x - led - r * 0.4, height: rect.height)
                drawText(ctx, caption, in: textRect, size: min(26, rect.height * 0.46),
                         colour: on ? readable(on: theme.accent, theme: theme) : theme.text)
            }
        }
    }

    /// One segment of a radio group.  Captions are at most three characters.
    static func segmentButton(theme: Theme, size: CGSize, caption: String, on: Bool, position: SegmentPosition) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
            let big: CGFloat = min(rect.height * 0.28, 16), small: CGFloat = 3
            let radii: (tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat)
            switch position {
            case .single: radii = (big, big, big, big)
            case .left: radii = (big, small, small, big)
            case .middle: radii = (small, small, small, small)
            case .right: radii = (small, big, big, small)
            }
            let path = roundedPath(rect, radii: radii)
            ctx.addPath(path)
            ctx.setFillColor((on ? theme.accent : theme.panel).cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
            ctx.setLineWidth(2 * theme.outline)
            ctx.strokePath()
            if on {
                // Soft top highlight so the lit segment reads as pressed-in light.
                ctx.saveGState()
                ctx.addPath(path); ctx.clip()
                if let g = linearGradient(RGBA(r: 1, g: 1, b: 1, a: 0.22), RGBA(r: 1, g: 1, b: 1, a: 0)) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.midY), options: [])
                }
                ctx.restoreGState()
            }
            drawText(ctx, caption, in: rect, size: min(30, rect.height * 0.46),
                     colour: on ? readable(on: theme.accent, theme: theme) : theme.text)
        }
    }

    /// Text colour that stays legible on the accent fill.
    static func readable(on fill: RGBA, theme: Theme) -> RGBA {
        let dark = RGBA(0x111216), light = RGBA(0xFFFFFF)
        return RGBA.contrast(dark, fill) >= RGBA.contrast(light, fill) ? dark : light
    }

    // MARK: - Panels and pages

    /// A transparent rounded card, optionally with a small heading.
    static func panelCard(theme: Theme, size: CGSize, title: String?) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            let path = uniformRounded(rect, 18)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: theme.shadow.withAlpha(theme.isDark ? 0.35 : 0.10).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(theme.panel.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(path)
            ctx.setStrokeColor(theme.panelEdge.cgColor)
            ctx.setLineWidth(1.5 * theme.outline)
            ctx.strokePath()
            if let title, !title.isEmpty {
                drawText(ctx, title.uppercased(), in: CGRect(x: rect.minX + 18, y: rect.maxY - 38, width: rect.width - 36, height: 28),
                         size: 22, colour: theme.textMuted, weight: "HelveticaNeue-Medium", leftAligned: true)
            }
        }
    }

    /// A full-page background: a very gentle vertical wash.
    static func pageBackground(theme: Theme, size: CGSize) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let top = theme.page.mixed(with: theme.isDark ? RGBA(0xFFFFFF) : RGBA(0xFFFFFF), theme.isDark ? 0.045 : 0.35)
            if let g = linearGradient(top, theme.page) {
                ctx.drawLinearGradient(g, start: CGPoint(x: size.width / 2, y: size.height), end: CGPoint(x: size.width / 2, y: 0), options: [])
            }
        }
    }

    // MARK: - Encoding helper for generated items

    static func png(_ image: CGImage?) -> Data? { image.flatMap(pngData) }
}

// MARK: - Combobox and step buttons

nonisolated extension AssetRenderer {

    /// The field of a combobox: a rounded well with a small chevron on the right.
    static func comboField(theme: Theme, size: CGSize) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            ctx.addPath(uniformRounded(rect, 14))
            ctx.setFillColor(theme.track.mixed(with: theme.panel, 0.5).cgColor)
            ctx.fillPath()
            ctx.addPath(uniformRounded(rect, 14))
            ctx.setStrokeColor(theme.panelEdge.cgColor)
            ctx.setLineWidth(2 * theme.outline)
            ctx.strokePath()
            // Chevron: tells the user the field opens a list.
            let c = CGPoint(x: rect.maxX - 22, y: rect.midY)
            ctx.setStrokeColor(theme.textMuted.cgColor)
            ctx.setLineWidth(3)
            ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.move(to: CGPoint(x: c.x - 7, y: c.y + 3))
            ctx.addLine(to: CGPoint(x: c.x, y: c.y - 4))
            ctx.addLine(to: CGPoint(x: c.x + 7, y: c.y + 3))
            ctx.strokePath()
        }
    }

    /// A square-ish button with a chevron pointing back (forward == false) or forward.
    static func stepButton(theme: Theme, size: CGSize, forward: Bool, on: Bool) -> CGImage? {
        render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            ctx.addPath(uniformRounded(rect, 14))
            ctx.setFillColor((on ? theme.accent : theme.panel).cgColor)
            ctx.fillPath()
            ctx.addPath(uniformRounded(rect, 14))
            ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
            ctx.setLineWidth(2 * theme.outline)
            ctx.strokePath()
            let colour = on ? readable(on: theme.accent, theme: theme) : theme.text
            let c = CGPoint(x: rect.midX, y: rect.midY)
            let half = rect.height * 0.28                  // chevron half-height
            let dx: CGFloat = (forward ? -half : half) * 0.5
            ctx.setStrokeColor(colour.cgColor)
            ctx.setLineWidth(max(4, rect.height * 0.1))
            ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.move(to: CGPoint(x: c.x + dx, y: c.y + half))
            ctx.addLine(to: CGPoint(x: c.x - dx, y: c.y))
            ctx.addLine(to: CGPoint(x: c.x + dx, y: c.y - half))
            ctx.strokePath()
        }
    }
}
