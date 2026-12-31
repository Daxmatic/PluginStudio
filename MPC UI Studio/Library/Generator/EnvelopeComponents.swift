//
//  EnvelopeComponents.swift
//  MPC UI Studio
//
//  The library's envelope: the MPC's own draggable ADSR curve, one parameter per stage (SDK ui-reference §6.13).
//  Drawn by the MPC from the theme colours, so it needs no artwork.
//

import CoreGraphics
import Foundation

nonisolated extension ComponentLibrary {

    static var displayItems: [LibraryItem] { [adsrEnvelope, adsrEnvelopeWithReadouts] }

    private static let envelopeSize = CGSize(width: 360, height: 170)
    /// With readouts the widget is wider, so four values such as "1250 ms" fit under the stages, and taller for the labels.
    private static let readoutsSize = CGSize(width: 480, height: 170 + 68)

    /// The Envelope widget's entry. Key order is the SDK's: styling, then the stage handles, then the optional curve keys.
    private static func envelopeEntry(theme: Theme, options: LibraryOptions, rect: CGRect) -> JSON {
        func handle(_ stage: Int) -> JSON {
            .string(options.parameter.map { "Parameter \($0 + stage)" } ?? "Invalid")
        }
        let data = JSON.object(JSONObject(pairs: [
            ("version", .int(1)), ("envelopeType", .string("ADSR")), ("envelopeStyle", .string("WithHeader")),
            ("envelopeName", .string("ENVELOPE")),
            ("backgroundColour", .string(theme.track.argbString)), ("scaleColour", .string(theme.panelEdge.argbString)),
            ("lineColour", .string(theme.accent.argbString)), ("fillColour", .string(theme.accent.withAlpha(0.25).argbString)),
            ("highlightColour", .string(theme.text.argbString)),
            ("lineWidth", .int(3)), ("handleWidth", .int(26)), ("handleHeight", .int(26)), ("handleShape", .string("Circle")),
            ("handleLineWidth", .int(2)), ("handleLineColour", .string(theme.text.argbString)),
            ("handleFillColour", .string(theme.track.argbString)), ("handleTextColour", .string(theme.text.argbString)),
            ("handleLineWidthOnPressed", .int(3)), ("handleLineColourOnPressed", .string(theme.text.argbString)),
            ("handleFillColourOnPressed", .string(theme.accent.argbString)),
            ("handleTextColourOnPressed", .string(theme.text.argbString)),
            ("handleArrowLineColourOnPressed", .string(theme.text.argbString)),
            ("handleArrowFillColourOnPressed", .string(theme.accent.argbString)),
            ("attackHandle", handle(0)), ("decayHandle", handle(1)), ("sustainHandle", handle(2)), ("releaseHandle", handle(3)),
            ("attackShapeHandle", .string("Invalid")), ("decayShapeHandle", .string("Invalid")),
            ("releaseShapeHandle", .string("Invalid")),
            ("forceHideShapeHandles", .bool(true)), ("forceCurveShape", .double(0.5)), ("curveType", .string("Quadratic"))
        ]))
        // The stage handles live in the widget's data, so the entry itself has no mapping.
        return EntryBuilder.entry(name: "ADSR envelope", type: "Envelope", data: data, rect: rect, parameter: nil)
    }

    private static var adsrEnvelope: LibraryItem {
        LibraryItem(
            id: "envelope-adsr", title: "ADSR Envelope",
            subtitle: "Draggable curve. Binds four parameters in a row: attack, decay, sustain, release",
            category: .displays, symbol: "waveform.path",
            make: { theme, options in
                let rect = CGRect(origin: options.origin, size: envelopeSize)
                return GeneratedComponent(entries: [envelopeEntry(theme: theme, options: options, rect: rect)], bounds: rect)
            },
            preview: { theme in envelopePreview(theme: theme, readouts: false) })
    }

    /// The envelope with a name and a value under each stage, read from the same four parameters. The value shows the
    /// parameter's own display text, so a time shows as ms and a level as dB when the plugin defines it that way.
    private static var adsrEnvelopeWithReadouts: LibraryItem {
        LibraryItem(
            id: "envelope-adsr-readouts", title: "ADSR Envelope + Readouts",
            subtitle: "The curve with each stage's name and value (ms, dB… as the plugin shows it) underneath. Binds four parameters in a row",
            category: .displays, symbol: "waveform.path.badge.plus",
            make: { theme, options in
                let rect = CGRect(origin: options.origin, size: readoutsSize)
                let curve = CGRect(origin: options.origin, size: CGSize(width: readoutsSize.width, height: envelopeSize.height))
                var entries = [envelopeEntry(theme: theme, options: options, rect: curve)]
                let column = rect.width / 4
                for stage in 0..<4 {
                    let parameter = options.parameter.map { $0 + stage }
                    let x = rect.minX + column * CGFloat(stage)
                    entries.append(textLabel("Stage \(stage + 1) name", kind: "Name",
                                             rect: CGRect(x: x, y: curve.maxY + 4, width: column, height: 28), parameter: parameter,
                                             size: 22, colour: theme.textMuted, style: "SemiBold",
                                             justification: "horizontallyCentred verticallyCentred", textCase: "Upper Case"))
                    entries.append(textLabel("Stage \(stage + 1) value", kind: "Value",
                                             rect: CGRect(x: x, y: curve.maxY + 32, width: column, height: 34), parameter: parameter,
                                             size: 30, colour: theme.accent, style: "Bold",
                                             justification: "horizontallyCentred verticallyCentred", textCase: "Original"))
                }
                return GeneratedComponent(entries: entries, bounds: rect)
            },
            preview: { theme in envelopePreview(theme: theme, readouts: true) })
    }

    /// The library card: the sample curve, and the readouts row when `readouts` is set.
    private static func envelopePreview(theme: Theme, readouts: Bool) -> CGImage? {
        let size = CGSize(width: 200, height: readouts ? 130 : 100)
        return AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            // CGContext's origin is bottom-left, the curve's is top-left; the readouts sit below the curve.
            let bottom: CGFloat = readouts ? 30 : 0
            let box = CGRect(x: 0, y: bottom, width: size.width, height: 100)
            ctx.setFillColor(theme.track.cgColor)
            ctx.fill(box)
            let points = EnvelopeShape.adsrPoints(in: CGRect(x: 0, y: 0, width: size.width, height: 100), values: EnvelopeShape.sample, inset: 14)
                .map { CGPoint(x: $0.x, y: box.maxY - $0.y) }
            guard let first = points.first else { return }
            let curve = CGMutablePath()
            curve.move(to: first)
            points.dropFirst().forEach { curve.addLine(to: $0) }
            let area = CGMutablePath()
            area.addPath(curve)
            area.addLine(to: CGPoint(x: points.last?.x ?? 0, y: bottom + 14))
            area.addLine(to: CGPoint(x: first.x, y: bottom + 14))
            ctx.setFillColor(theme.accent.withAlpha(0.25).cgColor)
            ctx.addPath(area); ctx.fillPath()
            ctx.setStrokeColor(theme.accent.cgColor); ctx.setLineWidth(3); ctx.setLineJoin(.round)
            ctx.addPath(curve); ctx.strokePath()
            for p in points.dropFirst().dropLast() {
                let dot = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
                ctx.setFillColor(theme.track.cgColor); ctx.fillEllipse(in: dot)
                ctx.setStrokeColor(theme.text.cgColor); ctx.setLineWidth(2); ctx.strokeEllipse(in: dot)
            }
            if readouts {
                let values = ["12 ms", "80 ms", "-6 dB", "300 ms"]
                for (n, text) in values.enumerated() {
                    AssetRenderer.drawText(ctx, text, in: CGRect(x: size.width / 4 * CGFloat(n), y: 6, width: size.width / 4, height: 20),
                                           size: 12, colour: theme.accent, leftAligned: false)
                }
            }
        }
    }
}
