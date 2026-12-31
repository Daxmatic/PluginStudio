//
//  FlatStyles.swift
//  MPC UI Studio
//
//  The Flat themes as styles, so they can be applied to a page like the downloaded ones. Plugin Studio makes
//  them itself: for each Flat theme a style folder (style.json, background.png, tile.png) and its slot widgets
//  in My Components ("Flat Navy - Knob" …), built the same way as the style pack's widgets: a 278 × 107 card
//  with a focus frame, the control, and name and value labels, opening the MPC's knob or menu editor.
//  The Combobox is made like every style's, from the theme (AppModel.ensureStyleCombobox).
//

import CoreGraphics
import Foundation

nonisolated enum FlatStyles {

    /// Raise when the artwork or the widgets change, so styles made by an older version are made again.
    static let generator = 1
    static let source = "Flat styles"
    static let cardSize = CGSize(width: 278, height: 107)
    private static let frames = 96

    /// The kinds made here; the Combobox comes from the model.
    static let kinds: [StyleKind] = [.knob, .bipolarKnob, .menuKnob, .fader, .toggle, .buttons(2), .buttons(3), .buttons(4)]

    /// Make the styles that are missing or were made by an older generator. True when anything was written.
    @concurrent
    static func ensure(_ themes: [Theme], styles: URL, components: URL) async -> Bool {
        var wrote = false
        for theme in themes where !isCurrent(theme, styles: styles) {
            do {
                try write(theme, styles: styles, components: components)
                wrote = true
            } catch {
                // Left for the next launch; the other styles still work.
            }
        }
        return wrote
    }

    static func isCurrent(_ theme: Theme, styles: URL) -> Bool {
        guard let data = try? Data(contentsOf: styles.appending(path: "\(theme.id)/style.json")),
              let json = try? JSONParser.parse(data) else { return false }
        return json["generator"]?.intValue == generator
    }

    /// The component folder of one widget: fixed, so making a style again replaces its widgets.
    static func componentFolder(_ theme: Theme, _ kind: StyleKind, in components: URL) -> URL {
        let slug = kind.label.lowercased().replacingOccurrences(of: " ", with: "-")
        return components.appending(path: "\(theme.id)-\(slug)", directoryHint: .isDirectory)
    }

    static func write(_ theme: Theme, styles: URL, components: URL) throws {
        let fm = FileManager.default
        for kind in kinds {
            let folder = componentFolder(theme, kind, in: components)
            try? fm.removeItem(at: folder)
            let made = widget(kind, theme: theme)
            try writeFiles(made.assets, into: folder)
            try writeJSON(made.document, to: folder.appending(path: "component.json"))
        }
        let folder = styles.appending(path: theme.id, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var art: [String: Data] = [:]
        art["background.png"] = AssetRenderer.png(AssetRenderer.render(width: 1280, height: 628) { ctx in
            ctx.setFillColor(theme.page.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 1280, height: 628))
        })
        art["tile.png"] = AssetRenderer.png(tile(theme))
        try writeFiles(art, into: folder)
        // style.json last: it marks the style as complete.
        try writeJSON(styleJSON(theme), to: folder.appending(path: "style.json"))
    }

    private static func writeFiles(_ files: [String: Data], into folder: URL) throws {
        for (relative, data) in files {
            let url = folder.appending(path: relative)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
    }

    private static func writeJSON(_ json: JSON, to url: URL) throws {
        try Data(JSONWriter.string(json, trailingNewline: true).utf8).write(to: url, options: .atomic)
    }

    static func styleJSON(_ theme: Theme) -> JSON {
        .object(JSONObject(pairs: [
            ("version", .int(1)), ("generator", .int(generator)), ("id", .string(theme.id)), ("title", .string(theme.name)),
            ("tab", .string(theme.name.uppercased())), ("background", .string(theme.page.hex)), ("card", .string(theme.panel.hex)),
            ("name", .string(theme.textMuted.hex)), ("value", .string(theme.text.hex)), ("heading", .string(theme.text.hex)),
            ("focus", .string(theme.accent.hex)), ("font", .string("Titillium Web"))
        ]))
    }

    // MARK: - Widgets

    struct Made {
        var document: JSON
        var assets: [String: Data]
    }

    static func widget(_ kind: StyleKind, theme: Theme) -> Made {
        let key = theme.id
        var assets: [String: Data] = [:]
        func asset(_ name: String, _ image: CGImage?) -> String {
            let path = "assets/\(key)-\(name).png"
            assets[path] = AssetRenderer.png(image)
            return path
        }
        let card = asset("card", AssetRenderer.render(width: 278, height: 107) { drawCard($0, theme) })
        let knobOverlay = "\(key) knob overlay"
        let bipolarOverlay = "\(key) knob overlay bipolar"
        let menuOverlay = "\(key) menu overlay"

        var children = [part("card", "Image", imageData(card), CGRect(origin: .zero, size: cardSize)),
                        part("focus", "Focus", focusData(theme), CGRect(origin: .zero, size: cardSize), visible: "WhenFocussed")]
        var overlays: [(String, JSON)] = []
        var opens: String
        var definition: String
        var entryName: String
        var extraEntries: [JSON] = []
        var strings: [JSON] = []

        switch kind {
        case .knob, .bipolarKnob, .menuKnob:
            let bipolar = kind == .bipolarKnob
            let strip = asset(bipolar ? "knob_bi" : "knob_uni",
                              AssetRenderer.knobStrip(theme: theme, style: .flat, size: 78, frames: frames, bipolar: bipolar))
            children.append(part("knob", "Knob", filmStrip(strip, version: 2), CGRect(x: 190, y: 14, width: 78, height: 78)))
            children += labels(theme, x: 14, width: 168)
            switch kind {
            case .bipolarKnob:
                (definition, entryName, opens) = ("\(key) knobBi", "Env Amt", bipolarOverlay)
                overlays.append((bipolarOverlay, knobOverlayDefinition(theme, bipolar: true)))
            case .menuKnob:
                (definition, entryName, opens) = ("\(key) knobUniMenu", "Mode", menuOverlay)
                overlays.append((menuOverlay, menuOverlayDefinition(theme)))
            default:
                (definition, entryName, opens) = ("\(key) knobUni", "Cutoff", knobOverlay)
                overlays.append((knobOverlay, knobOverlayDefinition(theme, bipolar: false)))
            }
        case .fader:
            let strip = asset("fader", faderStrip(theme))
            children.append(part("fader", "Knob", filmStrip(strip, version: 3, drag: "Vertical"), CGRect(x: 12, y: 4, width: 56, height: 99)))
            children += labels(theme, x: 78, width: 190)
            (definition, entryName, opens) = ("\(key) faderUni", "Volume", knobOverlay)
            overlays.append((knobOverlay, knobOverlayDefinition(theme, bipolar: false)))
        case .toggle:
            let off = asset("toggle_off", toggle(theme, on: false)), on = asset("toggle_on", toggle(theme, on: true))
            children += labels(theme, x: 96, width: 170)
            children.append(part("toggle", "Button", buttonData(on: on, off: off, id: 1, count: 1), CGRect(x: 4, y: 19, width: 84, height: 68)))
            (definition, entryName, opens) = ("\(key) toggle", "Filter On", knobOverlay)
            overlays.append((knobOverlay, knobOverlayDefinition(theme, bipolar: false)))
        case .buttons(let count):
            let rects = segmentRects(count)
            let off = asset("seg\(count)_off", segment(theme, size: rects[0].size, on: false))
            let on = asset("seg\(count)_on", segment(theme, size: rects[0].size, on: true))
            let hit = "assets/hit_area.png"
            assets[hit] = AssetRenderer.png(AssetRenderer.render(width: 8, height: 8) { _ in })
            children.append(nameLabel(theme, CGRect(x: 14, y: 2, width: 250, height: 38)))
            for (i, rect) in rects.enumerated() {
                children.append(part("seg \(i)", "Button", buttonData(on: on, off: off, id: i, count: count), rect))
            }
            (definition, entryName, opens) = ("\(key) radio\(count)", "Wave", knobOverlay)
            overlays.append((knobOverlay, knobOverlayDefinition(theme, bipolar: false)))
            let captions = Array(["Sin", "Tri", "Saw", "Sqr"].prefix(count))
            // The captions and tap areas lie on top of the card, as in the style pack, so the restyle writes the
            // parameter's own captions into them.
            for (i, rect) in rects.enumerated() {
                let style = EntryBuilder.textStyle(size: 30, colour: theme.text, style: "SemiBold", textCase: "Original")
                let data = JSON.object(JSONObject(pairs: [("version", .int(1)), ("textStyle", style), ("type", .string("Text")),
                                                          ("handleName", .string("Data")), ("text", .string(captions[i]))]))
                extraEntries.append(EntryBuilder.entry(name: "\(entryName) seg \(i)", type: "Label", data: data, rect: rect,
                                                       parameter: 0, focusable: false))
            }
            for (i, rect) in rects.enumerated() {
                extraEntries.append(EntryBuilder.entry(name: "\(entryName) seg \(i) tap", type: "Button",
                                                       data: buttonData(on: hit, off: hit, id: i, count: count), rect: rect,
                                                       parameter: 0, focusable: false))
            }
            strings.append(.object(JSONObject(pairs: [("key", .string("Parameter 0")), ("value", .array(captions.map(JSON.string)))])))
        case .combobox:
            preconditionFailure("The Combobox is made by the model")
        }

        var actions = [action("Mouse Down", "Q-Link", "")]
        if case .buttons = kind {} else if kind != .toggle { actions.append(action("Double Click", "Show Overlay", opens)) }
        actions.append(action("Enter Pressed", "Show Overlay", opens))

        let entry = EntryBuilder.entry(name: entryName, type: definition,
                                       data: .object(JSONObject(pairs: [("version", .int(1)), ("handleName", .string("Data"))])),
                                       rect: CGRect(origin: .zero, size: cardSize), parameter: 0)
        let definitions = [(definition, definitionJSON(actions: actions, children: children))] + overlays
        let document = JSON.object(JSONObject(pairs: [
            ("version", .int(1)), ("name", .string("\(theme.name) - \(kind.label)")), ("source", .string(source)),
            ("width", .double(cardSize.width)), ("height", .double(cardSize.height)),
            ("parameters", .array([.string("Parameter 0")])), ("replacementStrings", .array(strings)),
            ("definitions", .array(definitions.map { .object(JSONObject(pairs: [("key", .string($0.0)), ("value", $0.1)])) })),
            ("entries", .array([entry] + extraEntries))
        ]))
        return Made(document: document, assets: assets)
    }

    /// The button places of a 2-, 3- or 4-way group, as in the style pack.
    static func segmentRects(_ count: Int) -> [CGRect] {
        let width: CGFloat = count == 2 ? 120 : count == 3 ? 77 : 56
        let gap = (248 - width * CGFloat(count)) / CGFloat(max(count - 1, 1))
        return (0..<count).map { CGRect(x: 15 + CGFloat($0) * (width + gap), y: 44, width: width, height: 56) }
    }

    // MARK: JSON pieces

    private static func part(_ name: String, _ type: String, _ data: JSON, _ rect: CGRect, visible: String = "Always") -> JSON {
        .object(JSONObject(pairs: [
            ("version", .int(2)),
            ("componentData", .object(JSONObject(pairs: [("version", .int(1)), ("name", .string(name)), ("type", .string(type)), ("data", data)]))),
            ("handle remapping", .object(JSONObject(pairs: [("version", .int(1)), ("map", .array([]))]))),
            ("bounds", .object(JSONObject(pairs: [
                ("version", .int(1)), ("acceptsHWFocus", .string("No")), ("showWhenDataModelInvalid", .string("Show")),
                ("whenVisible", .string(visible)), ("boundsType", .string("Absolute")), ("bounds", .string(RectString.format(rect)))
            ])))
        ]))
    }

    private static func action(_ on: String, _ handler: String, _ extra: String) -> JSON {
        .object(JSONObject(pairs: [("version", .int(1)), ("onAction", .string(on)), ("handler", .string(handler)),
                                   ("handleName", .string(handler == "Focus Lost" ? "Focus Lost" : "Data")),
                                   ("additionalData", .string(extra))]))
    }

    private static func background(_ colour: String) -> JSON {
        let state = JSON.object(JSONObject(pairs: [("version", .int(1)), ("colour", .string(colour)), ("image", .string(""))]))
        return .object(JSONObject(pairs: [("version", .int(1)), ("focussed", state), ("unfocussed", state)]))
    }

    private static func definitionJSON(actions: [JSON], children: [JSON], colour: String = "00000000", ignoreMouse: Bool = false) -> JSON {
        .object(JSONObject(pairs: [
            ("version", .int(2)), ("actions", .array(actions)), ("backgroundData", background(colour)),
            ("ignoreMousePresses", .bool(ignoreMouse)), ("disableCoarseDataWheel", .bool(false)), ("componentsData", .array(children))
        ]))
    }

    private static func knobOverlayDefinition(_ theme: Theme, bipolar: Bool) -> JSON {
        let data = JSON.object(JSONObject(pairs: [
            ("version", .int(1)), ("actions", .array([action("Focus Lost", "Focus Lost", "")])),
            ("overlayType", .string("Knob With Header")), ("scaleType", .string("Linear")),
            ("polarityType", .string(bipolar ? "Bipolar" : "Unipolar")), ("showMinusSign", .bool(true)), ("handleName", .string("Data"))
        ]))
        return definitionJSON(actions: [], children: [part("overlay", "KnobOverlay", data, CGRect(x: 0, y: 0, width: 1280, height: 800))],
                              colour: theme.page.argbString, ignoreMouse: true)
    }

    private static func menuOverlayDefinition(_ theme: Theme) -> JSON {
        let data = JSON.object(JSONObject(pairs: [
            ("version", .int(1)), ("actions", .array([action("Focus Lost", "Focus Lost", "")])),
            ("withNumbers", .bool(false)), ("handleName", .string("Data"))
        ]))
        return definitionJSON(actions: [], children: [part("overlay", "MenuOverlay", data, CGRect(x: 0, y: 0, width: 1280, height: 800))],
                              colour: theme.page.argbString, ignoreMouse: true)
    }

    private static func imageData(_ path: String) -> JSON {
        .object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")), ("colour", .string("0")), ("image", .string(path))]))
    }

    private static func focusData(_ theme: Theme) -> JSON {
        .object(JSONObject(pairs: [
            ("version", .int(1)), ("backgroundColour", .string(theme.isDark ? "19ffffff" : "14000000")),
            ("outlineColour", .string(theme.accent.argbString)), ("backgroundInset", .double(4)), ("outlineThickness", .double(2))
        ]))
    }

    private static func filmStrip(_ path: String, version: Int, drag: String? = nil) -> JSON {
        var pairs: [(String, JSON)] = [("version", .int(version)), ("knobType", .string("FilmStrip")), ("filmStrip", .string(path)),
                                       ("numFrames", .int(frames)), ("invert", .bool(false))]
        if let drag { pairs.append(("dragOrientation", .string(drag))) }
        pairs.append(("handleName", .string("Data")))
        return .object(JSONObject(pairs: pairs))
    }

    private static func buttonData(on: String, off: String, id: Int, count: Int) -> JSON {
        .object(JSONObject(pairs: [
            ("version", .int(2)), ("onImage", .string(on)), ("offImage", .string(off)), ("buttonId", .int(id)),
            ("numButtonsInGroup", .int(count)), ("handleName", .string("Data")), ("gestureBehaviour", .string("Instant"))
        ]))
    }

    private static func label(_ name: String, kind: String, size: Double, style: String, colour: RGBA, rect: CGRect) -> JSON {
        let text = EntryBuilder.textStyle(size: size, colour: colour, style: style, justification: "left verticallyCentred", textCase: "Original")
        return part(name, "Label", .object(JSONObject(pairs: [("version", .int(1)), ("textStyle", text), ("type", .string(kind)),
                                                              ("handleName", .string("Data"))])), rect)
    }

    private static func nameLabel(_ theme: Theme, _ rect: CGRect) -> JSON {
        label("name", kind: "Name", size: 30, style: "SemiBold", colour: theme.textMuted, rect: rect)
    }

    private static func labels(_ theme: Theme, x: CGFloat, width: CGFloat) -> [JSON] {
        [nameLabel(theme, CGRect(x: x, y: 8, width: width, height: 38)),
         label("value", kind: "Value", size: 32, style: "Bold", colour: theme.text, rect: CGRect(x: x, y: 52, width: width, height: 44))]
    }

    // MARK: - Artwork

    /// The slot card: a flat panel with a hairline edge.
    static func drawCard(_ ctx: CGContext, _ theme: Theme) {
        let rect = CGRect(origin: .zero, size: cardSize).insetBy(dx: 1, dy: 1)
        let path = AssetRenderer.uniformRounded(rect, 10)
        ctx.addPath(path)
        ctx.setFillColor(theme.panel.cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(theme.panelEdge.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }

    /// A vertical fader as a film strip of 56 × 99 frames, frame 0 (the lowest value) at the top of the picture.
    static func faderStrip(_ theme: Theme) -> CGImage? {
        let size = CGSize(width: 56, height: 99)
        return AssetRenderer.render(width: Int(size.width), height: Int(size.height) * frames) { ctx in
            for frame in 0..<frames {
                let t = CGFloat(frame) / CGFloat(frames - 1)
                ctx.saveGState()
                ctx.translateBy(x: 0, y: CGFloat(frames - 1 - frame) * size.height)
                drawFader(ctx, theme, size: size, t: t)
                ctx.restoreGState()
            }
        }
    }

    private static func drawFader(_ ctx: CGContext, _ theme: Theme, size: CGSize, t: CGFloat) {
        // CoreGraphics is y-up: the bottom of the travel is the low y.
        let thumb = CGSize(width: 40, height: 16)
        let low = 6 + thumb.height / 2, high = size.height - 6 - thumb.height / 2
        let centreY = low + (high - low) * t
        let track = CGRect(x: size.width / 2 - 3, y: low, width: 6, height: high - low)
        ctx.addPath(AssetRenderer.uniformRounded(track, 3))
        ctx.setFillColor(theme.track.cgColor)
        ctx.fillPath()
        let fill = CGRect(x: track.minX, y: low, width: track.width, height: centreY - low)
        if fill.height > 0 {
            ctx.addPath(AssetRenderer.uniformRounded(fill, 3))
            ctx.setFillColor(theme.accent.cgColor)
            ctx.fillPath()
        }
        let cap = CGRect(x: (size.width - thumb.width) / 2, y: centreY - thumb.height / 2, width: thumb.width, height: thumb.height)
        ctx.addPath(AssetRenderer.uniformRounded(cap, 4))
        ctx.setFillColor(theme.capBottom.cgColor)
        ctx.fillPath()
        ctx.addPath(AssetRenderer.uniformRounded(cap, 4))
        ctx.setStrokeColor(theme.capEdge.cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()
        ctx.setFillColor(theme.pointer.cgColor)
        ctx.fill(CGRect(x: cap.minX + 6, y: cap.midY - 1.5, width: cap.width - 12, height: 3))
    }

    /// An on/off switch: a pill with a round thumb, the accent when on.
    static func toggle(_ theme: Theme, on: Bool) -> CGImage? {
        AssetRenderer.render(width: 84, height: 68) { ctx in
            let pill = CGRect(x: 10, y: 18, width: 64, height: 32)
            ctx.addPath(AssetRenderer.uniformRounded(pill, 16))
            ctx.setFillColor((on ? theme.accent : theme.track).cgColor)
            ctx.fillPath()
            let d: CGFloat = 24
            let x = on ? pill.maxX - 4 - d : pill.minX + 4
            ctx.setFillColor((on ? AssetRenderer.readable(on: theme.accent, theme: theme) : theme.textMuted).cgColor)
            ctx.fillEllipse(in: CGRect(x: x, y: pill.midY - d / 2, width: d, height: d))
        }
    }

    /// One button of a group. The caption is a label on top, so the lit one is a tint with an accent bar,
    /// which keeps the caption readable in every theme.
    static func segment(_ theme: Theme, size: CGSize, on: Bool) -> CGImage? {
        AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
            let path = AssetRenderer.uniformRounded(rect, 8)
            ctx.addPath(path)
            ctx.setFillColor((on ? theme.panel.mixed(with: theme.accent, 0.22) : theme.panel.mixed(with: theme.track, 0.55)).cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor((on ? theme.accent : theme.panelEdge).cgColor)
            ctx.setLineWidth(on ? 2 : 1.5)
            ctx.strokePath()
            if on {
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                ctx.setFillColor(theme.accent.cgColor)
                ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 5))
                ctx.restoreGState()
            }
        }
    }

    /// The picture the Sounds browser and Track Edit use: a row of knobs on the page colour.
    static func tile(_ theme: Theme) -> CGImage? {
        AssetRenderer.render(width: 540, height: 220) { ctx in
            ctx.setFillColor(theme.page.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 540, height: 220))
            let values = [0.25, 0.8, 0.5, 0.65, 0.15, 0.9, 0.4]
            for row in 0..<2 {
                for (i, t) in values.enumerated() {
                    let value = row == 0 ? t : 1 - t
                    guard let knob = AssetRenderer.knobFrame(theme: theme, style: .flat, size: 64, t: value, bipolar: false) else { continue }
                    ctx.draw(knob, in: CGRect(x: 14 + CGFloat(i) * 75, y: row == 0 ? 136 : 20, width: 64, height: 64))
                }
            }
        }
    }
}
