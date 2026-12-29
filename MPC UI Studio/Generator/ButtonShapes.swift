//
//  ButtonShapes.swift
//  MPC UI Studio
//
//  More on/off buttons for the Library: each shape draws its off and on picture from the theme.
//

import CoreGraphics
import Foundation

nonisolated enum ButtonShape: String, CaseIterable, Sendable {
    case squareLED, roundLED, pushKey, slideSwitch, flatText

    var title: String {
        switch self {
        case .squareLED: "Square LED Toggle"
        case .roundLED: "Round LED Button"
        case .pushKey: "Push Key"
        case .slideSwitch: "Slide Switch"
        case .flatText: "Flat Text Button"
        }
    }

    var subtitle: String {
        switch self {
        case .squareLED: "Rounded square with a light bar"
        case .roundLED: "Round button with a glowing ring"
        case .pushKey: "Raised key that lights when on"
        case .slideSwitch: "Pill with a sliding thumb"
        case .flatText: "Flat label that lights up"
        }
    }

    var symbol: String {
        switch self {
        case .squareLED: "square.fill"
        case .roundLED: "circle.circle"
        case .pushKey: "rectangle.fill"
        case .slideSwitch: "switch.2"
        case .flatText: "textformat"
        }
    }

    var size: CGSize {
        self == .roundLED ? CGSize(width: 72, height: 72) : CGSize(width: 136, height: 64)
    }

    /// Whether the picture has room for a caption.
    var hasCaption: Bool { self != .roundLED && self != .slideSwitch }
}

nonisolated extension AssetRenderer {

    static func shapedButton(_ shape: ButtonShape, theme: Theme, on: Bool, caption: String?) -> CGImage? {
        let size = shape.size
        return render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            let text = caption.flatMap { $0.isEmpty ? nil : $0 }

            switch shape {
            case .squareLED:
                let path = uniformRounded(rect, 10)
                ctx.addPath(path); ctx.setFillColor(theme.panel.cgColor); ctx.fillPath()
                ctx.addPath(path); ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
                ctx.setLineWidth(2 * theme.outline); ctx.strokePath()
                // The light bar along the bottom.
                let bar = CGRect(x: rect.minX + 14, y: rect.minY + 8, width: rect.width - 28, height: 6)
                ctx.saveGState()
                if on { ctx.setShadow(offset: .zero, blur: 10, color: theme.accent.withAlpha(0.9).cgColor) }
                ctx.addPath(uniformRounded(bar, 3))
                ctx.setFillColor((on ? theme.accent : theme.track).cgColor)
                ctx.fillPath()
                ctx.restoreGState()
                if let text {
                    drawText(ctx, text, in: CGRect(x: rect.minX, y: rect.minY + 14, width: rect.width, height: rect.height - 14),
                             size: min(26, rect.height * 0.42), colour: on ? theme.accent : theme.text)
                }

            case .roundLED:
                let disc = rect.insetBy(dx: 4, dy: 4)
                ctx.setFillColor(theme.panel.cgColor); ctx.fillEllipse(in: disc)
                ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
                ctx.setLineWidth(4 * theme.outline)
                ctx.saveGState()
                if on { ctx.setShadow(offset: .zero, blur: 12, color: theme.accent.withAlpha(0.9).cgColor) }
                ctx.strokeEllipse(in: disc)
                ctx.restoreGState()
                let core = disc.insetBy(dx: disc.width * 0.3, dy: disc.height * 0.3)
                ctx.setFillColor((on ? theme.accent : theme.track).cgColor)
                ctx.fillEllipse(in: core)

            case .pushKey:
                let path = uniformRounded(rect, 8)
                ctx.saveGState()
                ctx.addPath(path); ctx.clip()
                if let g = linearGradient(theme.capTop, theme.capBottom) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
                }
                if on, let glow = linearGradient(theme.accent.withAlpha(0.0), theme.accent.withAlpha(0.55)) {
                    ctx.drawLinearGradient(glow, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
                }
                ctx.restoreGState()
                ctx.addPath(path); ctx.setStrokeColor((on ? theme.accent : theme.capEdge).cgColor)
                ctx.setLineWidth(2 * theme.outline); ctx.strokePath()
                if let text {
                    // The key's text sits on the cap, so it takes the cap's own contrast; the glow shows it is on.
                    let ink = RGBA.contrast(theme.text, theme.capTop) >= RGBA.contrast(theme.page, theme.capTop) ? theme.text : theme.page
                    drawText(ctx, text, in: rect, size: min(28, rect.height * 0.44), colour: ink)
                }

            case .slideSwitch:
                let track = rect.insetBy(dx: 0, dy: rect.height * 0.12)
                let r = track.height / 2
                ctx.addPath(uniformRounded(track, r))
                ctx.setFillColor((on ? theme.accent : theme.track).cgColor); ctx.fillPath()
                ctx.addPath(uniformRounded(track, r))
                ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
                ctx.setLineWidth(2 * theme.outline); ctx.strokePath()
                let thumb = track.height - 10
                let x = on ? track.maxX - thumb - 5 : track.minX + 5
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: theme.shadow.cgColor)
                ctx.setFillColor(theme.capTop.cgColor)
                ctx.fillEllipse(in: CGRect(x: x, y: track.midY - thumb / 2, width: thumb, height: thumb))
                ctx.restoreGState()

            case .flatText:
                let path = uniformRounded(rect, 6)
                ctx.addPath(path); ctx.setFillColor((on ? theme.accent.withAlpha(0.16) : theme.panel).cgColor); ctx.fillPath()
                ctx.addPath(path); ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
                ctx.setLineWidth(1.5 * theme.outline); ctx.strokePath()
                drawText(ctx, text ?? "", in: rect, size: min(28, rect.height * 0.44), colour: on ? theme.accent : theme.text)
            }
        }
    }
}
