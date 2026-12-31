//
//  BankComponents.swift
//  MPC UI Studio
//
//  The button bank: one slot-sized card (278 x 107) with four on/off buttons in a 2 x 2 grid, each bound to its
//  own parameter, so switches such as Sync, FM or MPE On share a card instead of taking a slot each.
//
//  Each button shows its parameter's name. Every entry takes the taps inside its rectangle, a Label too, and a
//  later entry is on top (SDK ui-reference §6.4, "Buttons with captions"), so the name is placed before its
//  button and the button's pictures are transparent in the middle: the whole button stays tappable, and the name
//  follows the parameter when the button is rebound. Nothing comes nearer than 4 px to the card's edge.
//

import CoreGraphics
import Foundation

nonisolated extension ComponentLibrary {

    static let bankSize = SlotGrid.slotSize
    /// The bank's four buttons, in reading order, relative to the card's top-left corner.
    static let bankCells: [CGRect] = {
        let edge = CardLayout.edge
        // Rows only 3 px apart, so each button keeps the 48 px a touch control needs.
        let gapX: CGFloat = 5, gapY: CGFloat = 3
        let width = ((bankSize.width - 2 * edge - gapX) / 2).rounded(.down)
        let height = ((bankSize.height - 2 * edge - gapY) / 2).rounded(.down)
        return (0..<4).map { n in
            CGRect(x: edge + CGFloat(n % 2) * (width + gapX), y: edge + CGFloat(n / 2) * (height + gapY), width: width, height: height)
        }
    }()
    /// The name's text size: the stage minimum, so about eight characters ("Hard Sync") fit a button.
    static let bankTextSize: Double = 30

    static var buttonBank: LibraryItem {
        LibraryItem(
            id: "button-bank-2x2", title: "Button Bank · 2×2",
            subtitle: "Four on/off buttons in one slot, each with its own parameter and its name on it",
            category: .buttons, symbol: "square.grid.2x2", parameterCount: 4,
            make: { theme, options in
                let card = CGRect(origin: options.origin, size: bankSize)
                let size = bankCells[0].size
                let tag = "\(slug(theme))-\(Int(size.width))x\(Int(size.height))"
                let backPath = "studio/bank-card-\(slug(theme)).png"
                let onPath = "studio/bank-on-\(tag).png", offPath = "studio/bank-off-\(tag).png"
                guard let back = AssetRenderer.png(bankCard(theme: theme, size: bankSize)),
                      let on = AssetRenderer.png(bankButton(theme: theme, size: size, on: true)),
                      let off = AssetRenderer.png(bankButton(theme: theme, size: size, on: false)) else { return nil }
                let backData = JSON.object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                                             ("colour", .string("0")), ("image", .string(backPath))]))
                var entries = [EntryBuilder.entry(name: "Bank card", type: "Image", data: backData, rect: card,
                                                  parameter: nil, focusable: false, hideWhenInvalid: false)]
                for (n, cell) in bankCells.enumerated() {
                    let rect = cell.offsetBy(dx: card.minX, dy: card.minY)
                    let parameter = options.parameter(forPart: n)
                    // The name first, under the button, clear of the light bar along the button's bottom.
                    entries.append(textLabel("Bank \(n + 1) name", kind: "Name",
                                             rect: CGRect(x: rect.minX + 6, y: rect.minY + 2, width: rect.width - 12, height: rect.height - 10),
                                             parameter: parameter, size: bankTextSize, colour: theme.text, style: "SemiBold",
                                             justification: "horizontallyCentred verticallyCentred", textCase: "Original"))
                    let data = JSON.object(JSONObject(pairs: [
                        ("version", .int(2)), ("onImage", .string(onPath)), ("offImage", .string(offPath)),
                        ("buttonId", .int(1)), ("numButtonsInGroup", .int(1)), ("handleName", .string("Data")),
                        ("gestureBehaviour", .string("Instant"))
                    ]))
                    entries.append(EntryBuilder.entry(name: "Bank \(n + 1) button", type: "Button", data: data, rect: rect, parameter: parameter))
                }
                return GeneratedComponent(assets: [backPath: back, onPath: on, offPath: off], entries: entries, bounds: card)
            },
            preview: { theme in bankPreview(theme: theme, names: ["Sync", "FM", "Ring", "Key"], lit: [0, 3]) })
    }

    static let radioBankID = "radio-bank-2x2"

    /// The same 2 x 2 card as a radio group for one choice parameter: up to four buttons bound to it, numbered 0…3
    /// (SDK ui-reference §6.4), each with its choice name as fixed text under it. A choice of two or three gets that
    /// many buttons, because the MPC divides the parameter into as many steps as the group has buttons.
    static var radioBank: LibraryItem {
        LibraryItem(
            id: radioBankID, title: "Radio Bank · 2×2",
            subtitle: "A choice of up to four (a waveform…) as four big buttons in one slot, with the full names",
            category: .buttons, symbol: "square.grid.2x2.fill", segments: 4,
            make: { theme, options in
                let card = CGRect(origin: options.origin, size: bankSize)
                let names = radioBankNames(options)
                let size = bankCells[0].size
                let tag = "\(slug(theme))-\(Int(size.width))x\(Int(size.height))"
                let backPath = "studio/bank-card-\(slug(theme)).png"
                let onPath = "studio/bank-on-\(tag).png", offPath = "studio/bank-off-\(tag).png"
                guard let back = AssetRenderer.png(bankCard(theme: theme, size: bankSize)),
                      let on = AssetRenderer.png(bankButton(theme: theme, size: size, on: true)),
                      let off = AssetRenderer.png(bankButton(theme: theme, size: size, on: false)) else { return nil }
                let backData = JSON.object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                                             ("colour", .string("0")), ("image", .string(backPath))]))
                var entries = [EntryBuilder.entry(name: "Bank card", type: "Image", data: backData, rect: card,
                                                  parameter: nil, focusable: false, hideWhenInvalid: false)]
                for (n, name) in names.enumerated() {
                    let rect = bankCells[n].offsetBy(dx: card.minX, dy: card.minY)
                    // Fixed text needs a valid handle to draw: it is bound to the group's own parameter.
                    var caption = textLabel("Radio \(n + 1) text", kind: "Text",
                                            rect: CGRect(x: rect.minX + 6, y: rect.minY + 2, width: rect.width - 12, height: rect.height - 10),
                                            parameter: options.parameter, size: bankTextSize, colour: theme.text, style: "SemiBold",
                                            justification: "horizontallyCentred verticallyCentred", textCase: "Original")
                    caption.setValue(.string(name), at: [.key("componentData"), .key("data"), .key("text")])
                    entries.append(caption)
                    let data = JSON.object(JSONObject(pairs: [
                        ("version", .int(2)), ("onImage", .string(onPath)), ("offImage", .string(offPath)),
                        ("buttonId", .int(n)), ("numButtonsInGroup", .int(names.count)), ("handleName", .string("Data")),
                        ("gestureBehaviour", .string("Instant"))
                    ]))
                    entries.append(EntryBuilder.entry(name: "Radio \(name)", type: "Button", data: data, rect: rect, parameter: options.parameter))
                }
                var replacements: [JSON] = []
                // The data wheel and the Q-Link knob step through the same choices.
                if let parameter = options.parameter, options.fullNames.count == names.count {
                    replacements.append(.object(JSONObject(pairs: [
                        ("key", .string("Parameter \(parameter)")), ("value", .array(options.fullNames.map { .string($0) }))
                    ])))
                }
                return GeneratedComponent(assets: [backPath: back, onPath: on, offPath: off], entries: entries,
                                          replacementStrings: replacements, bounds: card)
            },
            preview: { theme in bankPreview(theme: theme, names: ["Sine", "Tri", "Saw", "Pulse"], lit: [2]) })
    }

    /// The button names: the parameter's own choices when it has two to four, else the captions (four).
    static func radioBankNames(_ options: LibraryOptions) -> [String] {
        if (2...4).contains(options.fullNames.count) { return options.fullNames }
        let captions = Array(options.captions.prefix(4))
        return captions.count >= 2 ? captions : ["1", "2", "3", "4"]
    }

    /// The card behind the buttons.
    private static func bankCard(theme: Theme, size: CGSize) -> CGImage? {
        AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            ctx.addPath(AssetRenderer.uniformRounded(rect, 10))
            ctx.setFillColor(theme.panel.cgColor)
            ctx.fillPath()
        }
    }

    /// A button's picture: an outline and a light bar along the bottom, and nothing in the middle, where its name shows.
    static func bankButton(theme: Theme, size: CGSize, on: Bool) -> CGImage? {
        AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
            let shape = AssetRenderer.uniformRounded(rect, 8)
            if on {
                // A faint wash, light enough for the name to read through it.
                ctx.addPath(shape); ctx.setFillColor(theme.accent.withAlpha(0.14).cgColor); ctx.fillPath()
            }
            ctx.addPath(shape)
            ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
            ctx.setLineWidth(on ? 2 * theme.outline : theme.outline)
            ctx.strokePath()
            // CGContext's origin is bottom-left: the bar sits just above the bottom edge.
            let bar = CGRect(x: rect.minX + 16, y: rect.minY + 4, width: rect.width - 32, height: 4)
            ctx.saveGState()
            if on { ctx.setShadow(offset: .zero, blur: 8, color: theme.accent.withAlpha(0.9).cgColor) }
            ctx.addPath(AssetRenderer.uniformRounded(bar, 2))
            ctx.setFillColor((on ? theme.accent : theme.track).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    /// The library card: the bank with sample names, the `lit` ones on.
    private static func bankPreview(theme: Theme, names: [String], lit: Set<Int>) -> CGImage? {
        AssetRenderer.render(width: Int(bankSize.width), height: Int(bankSize.height)) { ctx in
            if let back = bankCard(theme: theme, size: bankSize) { ctx.draw(back, in: CGRect(origin: .zero, size: bankSize)) }
            for (n, name) in names.prefix(4).enumerated() {
                let cell = bankCells[n]
                // Flip the cell for CGContext's bottom-left origin.
                let rect = CGRect(x: cell.minX, y: bankSize.height - cell.maxY, width: cell.width, height: cell.height)
                AssetRenderer.drawText(ctx, name, in: rect.insetBy(dx: 6, dy: 4).offsetBy(dx: 0, dy: 3),
                                       size: CGFloat(bankTextSize), colour: theme.text)
                if let button = bankButton(theme: theme, size: cell.size, on: lit.contains(n)) { ctx.draw(button, in: rect) }
            }
        }
    }
}
