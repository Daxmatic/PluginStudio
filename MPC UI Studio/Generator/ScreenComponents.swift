//
//  ScreenComponents.swift
//  MPC UI Studio
//
//  Three ideas taken from the JV-880, MS2KR and Profit-5 skins:
//  - an LCD readout: one glass field that shows a value in big text and takes touch, the data wheel and a Q-Link
//  - a paged grid: fixed tiles plus PAGE buttons, the plugin rewrites the tile text on each page (a list that scrolls)
//  - switchable backgrounds: full-page pictures shown one at a time by a choice parameter
//

import CoreGraphics
import Foundation

nonisolated extension ComponentLibrary {

    static var screenItems: [LibraryItem] { [lcdReadout, pagedGrid, switchableBackgrounds] }

    // MARK: Shared pieces

    private static func imageEntry(_ name: String, path: String, rect: CGRect, colour: String = "0",
                                   visibleWhen: (parameter: Int, choice: Int, count: Int)? = nil) -> JSON {
        EntryBuilder.entry(name: name, type: "Image",
                           data: .object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                                            ("colour", .string(colour)), ("image", .string(path))])),
                           rect: rect, parameter: nil, focusable: false, visibleWhen: visibleWhen)
    }

    private static func textLabel(_ name: String, kind: String, rect: CGRect, parameter: Int?, size: Double, colour: RGBA,
                                  style: String = "Bold", justification: String = "left verticallyCentred",
                                  textCase: String = "Original") -> JSON {
        let data = JSON.object(JSONObject(pairs: [
            ("version", .int(1)),
            ("textStyle", EntryBuilder.textStyle(size: size, colour: colour, style: style, justification: justification, textCase: textCase)),
            ("type", .string(kind)), ("handleName", .string(parameter == nil ? "Invalid" : "Data"))
        ]))
        return EntryBuilder.entry(name: name, type: "Label", data: data, rect: rect, parameter: parameter, focusable: false)
    }

    // MARK: LCD readout

    private static let lcdSize = CGSize(width: 320, height: 100)

    private static func lcdGlass(theme: Theme, size: CGSize) -> CGImage? {
        AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
            ctx.addPath(AssetRenderer.uniformRounded(rect, 12))
            ctx.setFillColor(theme.page.mixed(with: theme.accent, 0.06).cgColor)
            ctx.fillPath()
            ctx.addPath(AssetRenderer.uniformRounded(rect, 12))
            ctx.setStrokeColor(theme.panelEdge.cgColor)
            ctx.setLineWidth(3)
            ctx.strokePath()
            // A faint line along the top edge, like light on glass.
            ctx.setStrokeColor(RGBA(r: 1, g: 1, b: 1, a: 0.08).cgColor)
            ctx.setLineWidth(2)
            ctx.move(to: CGPoint(x: rect.minX + 14, y: rect.maxY - 5))
            ctx.addLine(to: CGPoint(x: rect.maxX - 14, y: rect.maxY - 5))
            ctx.strokePath()
        }
    }

    private static var lcdReadout: LibraryItem {
        LibraryItem(
            id: "lcd-readout", title: "LCD Readout",
            subtitle: "Glass field: the name small, the value big. Drag it, turn the data wheel or Q-Link it",
            category: .displays, symbol: "display",
            make: { theme, options in
                guard let png = AssetRenderer.png(lcdGlass(theme: theme, size: lcdSize)) else { return nil }
                let path = "studio/lcd-\(slug(theme)).png"
                let rect = CGRect(origin: options.origin, size: lcdSize)
                let nameRect = CGRect(x: rect.minX + 18, y: rect.minY + 8, width: rect.width - 36, height: 30)
                let valueRect = CGRect(x: rect.minX + 18, y: rect.minY + 38, width: rect.width - 36, height: 54)
                // An invisible value slider over the glass makes the whole field a control: drag, data wheel, Q-Link.
                let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
                let slider = JSON.object(JSONObject(pairs: [
                    ("version", .int(4)), ("knobType", .string("ValueSlider")),
                    ("textStyle", EntryBuilder.textStyle(size: 20, colour: clear, style: "Regular", textCase: "Original")),
                    ("dragOrientation", .string("Horizontal")), ("handleName", .string("Data"))
                ]))
                return GeneratedComponent(
                    assets: [path: png],
                    entries: [
                        imageEntry("LCD glass", path: path, rect: rect),
                        textLabel("LCD name", kind: "Name", rect: nameRect, parameter: options.parameter, size: 22,
                                  colour: theme.textMuted, style: "SemiBold", textCase: "Upper Case"),
                        textLabel("LCD value", kind: "Value", rect: valueRect, parameter: options.parameter, size: 40, colour: theme.accent),
                        EntryBuilder.entry(name: "LCD touch", type: "Knob", data: slider, rect: rect, parameter: options.parameter)
                    ],
                    bounds: rect)
            },
            preview: { theme in
                AssetRenderer.render(width: 200, height: 70) { ctx in
                    if let glass = lcdGlass(theme: theme, size: CGSize(width: 200, height: 70)) {
                        ctx.draw(glass, in: CGRect(x: 0, y: 0, width: 200, height: 70))
                    }
                    AssetRenderer.drawText(ctx, "CUTOFF", in: CGRect(x: 14, y: 42, width: 170, height: 18), size: 13,
                                           colour: theme.textMuted, leftAligned: true)
                    AssetRenderer.drawText(ctx, "1250 Hz", in: CGRect(x: 14, y: 10, width: 170, height: 32), size: 26,
                                           colour: theme.accent, leftAligned: true)
                }
            })
    }

    // MARK: Paged grid

    static let gridColumns = 4, gridRows = 2

    /// Parameters a paged grid binds, from the chosen one: a tile each, then PAGE <, PAGE >, then the page text.
    static var gridParameterCount: Int { gridColumns * gridRows + 3 }

    private static var pagedGrid: LibraryItem {
        LibraryItem(
            id: "paged-grid", title: "Paged Grid",
            subtitle: "A list that scrolls: \(gridColumns * gridRows) tiles and PAGE buttons; the plugin rewrites the tiles each page. Binds \(gridParameterCount) parameters in a row",
            category: .panels, symbol: "square.grid.3x2",
            make: { theme, options in
                let tile = CGSize(width: 150, height: 56), gap: CGFloat = 8
                let step = CGSize(width: 90, height: 56)
                func png(_ image: CGImage?) -> Data? { AssetRenderer.png(image) }
                guard let tileOn = png(AssetRenderer.segmentButton(theme: theme, size: tile, caption: "", on: true, position: .single)),
                      let tileOff = png(AssetRenderer.segmentButton(theme: theme, size: tile, caption: "", on: false, position: .single)),
                      let backOn = png(AssetRenderer.stepButton(theme: theme, size: step, forward: false, on: true)),
                      let backOff = png(AssetRenderer.stepButton(theme: theme, size: step, forward: false, on: false)),
                      let nextOn = png(AssetRenderer.stepButton(theme: theme, size: step, forward: true, on: true)),
                      let nextOff = png(AssetRenderer.stepButton(theme: theme, size: step, forward: true, on: false)) else { return nil }
                let tag = slug(theme)
                let paths = (tileOn: "studio/grid-tile-on-\(tag).png", tileOff: "studio/grid-tile-off-\(tag).png",
                             backOn: "studio/grid-back-on-\(tag).png", backOff: "studio/grid-back-off-\(tag).png",
                             nextOn: "studio/grid-next-on-\(tag).png", nextOff: "studio/grid-next-off-\(tag).png")
                func param(_ n: Int) -> Int? { options.parameter.map { $0 + n } }
                func button(_ name: String, on: String, off: String, rect: CGRect, parameter: Int?) -> JSON {
                    EntryBuilder.entry(name: name, type: "Button", data: .object(JSONObject(pairs: [
                        ("version", .int(2)), ("onImage", .string(on)), ("offImage", .string(off)),
                        ("buttonId", .int(1)), ("numButtonsInGroup", .int(1)), ("handleName", .string("Data")),
                        ("gestureBehaviour", .string("Instant"))])), rect: rect, parameter: parameter)
                }

                var entries: [JSON] = []
                let tiles = gridColumns * gridRows
                for i in 0..<tiles {
                    let col = i % gridColumns, row = i / gridColumns
                    let rect = CGRect(x: options.origin.x + CGFloat(col) * (tile.width + gap),
                                      y: options.origin.y + CGFloat(row) * (tile.height + gap), width: tile.width, height: tile.height)
                    entries.append(button("Tile \(i + 1)", on: paths.tileOn, off: paths.tileOff, rect: rect, parameter: param(i)))
                    // The tile's text is its parameter's value: the plugin changes it when the page changes.
                    entries.append(textLabel("Tile \(i + 1) text", kind: "Value", rect: rect.insetBy(dx: 8, dy: 0), parameter: param(i),
                                             size: 24, colour: theme.text, style: "SemiBold", justification: "horizontallyCentred verticallyCentred"))
                }
                let width = CGFloat(gridColumns) * tile.width + CGFloat(gridColumns - 1) * gap
                let barY = options.origin.y + CGFloat(gridRows) * (tile.height + gap)
                entries.append(button("Page back", on: paths.backOn, off: paths.backOff,
                                      rect: CGRect(x: options.origin.x, y: barY, width: step.width, height: step.height), parameter: param(tiles)))
                entries.append(textLabel("Page text", kind: "Value",
                                         rect: CGRect(x: options.origin.x + step.width + gap, y: barY, width: width - 2 * (step.width + gap), height: step.height),
                                         parameter: param(tiles + 2), size: 26, colour: theme.textMuted,
                                         justification: "horizontallyCentred verticallyCentred"))
                entries.append(button("Page next", on: paths.nextOn, off: paths.nextOff,
                                      rect: CGRect(x: options.origin.x + width - step.width, y: barY, width: step.width, height: step.height),
                                      parameter: param(tiles + 1)))
                return GeneratedComponent(
                    assets: [paths.tileOn: tileOn, paths.tileOff: tileOff, paths.backOn: backOn, paths.backOff: backOff,
                             paths.nextOn: nextOn, paths.nextOff: nextOff],
                    entries: entries,
                    bounds: CGRect(x: options.origin.x, y: options.origin.y, width: width, height: barY + step.height - options.origin.y))
            },
            preview: { theme in
                let tile = CGSize(width: 50, height: 22)
                return AssetRenderer.render(width: 4 * 54, height: 3 * 26) { ctx in
                    for i in 0..<8 {
                        guard let image = AssetRenderer.segmentButton(theme: theme, size: tile, caption: "", on: i == 1, position: .single) else { continue }
                        ctx.draw(image, in: CGRect(x: CGFloat(i % 4) * 54, y: CGFloat(2 - i / 4) * 26, width: tile.width, height: tile.height))
                    }
                    for (n, forward) in [false, true].enumerated() {
                        guard let image = AssetRenderer.stepButton(theme: theme, size: CGSize(width: 50, height: 22), forward: forward, on: false) else { continue }
                        ctx.draw(image, in: CGRect(x: CGFloat(n * 3) * 54, y: 0, width: 50, height: 22))
                    }
                }
            })
    }

    // MARK: Switchable backgrounds

    static let backgroundLayers = 3

    private static func layerImage(theme: Theme, size: CGSize, layer: Int) -> CGImage? {
        AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            if let base = AssetRenderer.pageBackground(theme: theme, size: size) {
                ctx.draw(base, in: CGRect(origin: .zero, size: size))
            }
            // Each layer leans a little further towards the accent, so you can see which one is showing.
            ctx.setFillColor(theme.accent.withAlpha(0.07 * Double(layer)).cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    private static var switchableBackgrounds: LibraryItem {
        LibraryItem(
            id: "page-layers", title: "Switchable Backgrounds",
            subtitle: "\(backgroundLayers) full-page pictures stacked in one place; a choice parameter picks which one shows",
            category: .panels, symbol: "square.3.layers.3d",
            make: { theme, options in
                let size = MPCScreen.tabArea.size
                var assets: [String: Data] = [:]
                var entries: [JSON] = []
                for layer in 0..<backgroundLayers {
                    guard let png = AssetRenderer.png(layerImage(theme: theme, size: size, layer: layer)) else { return nil }
                    let path = "studio/layer-\(layer + 1)-\(slug(theme)).png"
                    assets[path] = png
                    let when = options.parameter.map { (parameter: $0, choice: layer, count: backgroundLayers) }
                    entries.append(imageEntry("Background layer \(layer + 1)", path: path, rect: MPCScreen.tabArea,
                                              colour: theme.page.argbString, visibleWhen: when))
                }
                return GeneratedComponent(assets: assets, entries: entries, bounds: MPCScreen.tabArea)
            },
            preview: { theme in
                let size = CGSize(width: 160, height: 100)
                return AssetRenderer.render(width: 160, height: 100) { ctx in
                    for layer in (0..<3).reversed() {
                        guard let image = layerImage(theme: theme, size: CGSize(width: 110, height: 70), layer: layer) else { continue }
                        ctx.draw(image, in: CGRect(x: CGFloat(layer) * 25, y: size.height - 70 - CGFloat(layer) * 15, width: 110, height: 70))
                        ctx.setStrokeColor(theme.panelEdge.cgColor)
                        ctx.stroke(CGRect(x: CGFloat(layer) * 25, y: size.height - 70 - CGFloat(layer) * 15, width: 110, height: 70))
                    }
                }
            })
    }
}
