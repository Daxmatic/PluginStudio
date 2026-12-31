//
//  ComponentLibrary.swift
//  MPC UI Studio
//
//  The studio's own component library: designed here, not copied from the
//  SDK's stock kit.  Each item renders its artwork from a Theme and returns
//  ready-to-insert TUI.json entries (docs/ui-reference.md §4.4, §6).
//

import CoreGraphics
import Foundation

// MARK: - Entry builder

/// Builds componentsData entries in the exact shape and key order the MPC parser expects.
nonisolated enum EntryBuilder {

    static func entry(name: String, type: String, data: JSON, rect: CGRect, parameter: Int?,
                      focusable: Bool = true, hideWhenInvalid: Bool = true,
                      visibleWhen: (parameter: Int, choice: Int, count: Int)? = nil) -> JSON {
        let componentData = JSON.object(JSONObject(pairs: [
            ("version", .int(1)), ("name", .string(name)), ("type", .string(type)), ("data", data)
        ]))
        var map: [JSON] = []
        if let parameter {
            map.append(.object(JSONObject(pairs: [("key", .string("Data")), ("value", .string("Parameter \(parameter)"))])))
        }
        let remapping = JSON.object(JSONObject(pairs: [("version", .int(1)), ("map", .array(map))]))
        var boundsPairs: [(String, JSON)] = [
            ("version", .int(visibleWhen == nil ? 1 : 2)),
            ("acceptsHWFocus", .string(focusable ? "Yes" : "No")),
            ("showWhenDataModelInvalid", .string((parameter != nil && hideWhenInvalid) || visibleWhen != nil ? "Hide" : "Show")),
            ("whenVisible", .string("Always")),
            ("boundsType", .string("Absolute")),
            ("bounds", .string(RectString.format(rect)))
        ]
        // Shown only while a choice parameter has this value (the page layers of the skins that switch screens).
        if let visibleWhen {
            boundsPairs.append(("additionalInvalidatingHandles", .array([
                .string("IndexedEnabling/\(visibleWhen.choice)/\(visibleWhen.count)/Parameter \(visibleWhen.parameter)")])))
        }
        let bounds = JSON.object(JSONObject(pairs: boundsPairs))
        return .object(JSONObject(pairs: [
            ("version", .int(2)), ("componentData", componentData),
            ("handle remapping", remapping), ("bounds", bounds)
        ]))
    }

    static func textStyle(size: Double, colour: RGBA, style: String = "SemiBold",
                          justification: String = "horizontallyCentred verticallyCentred",
                          textCase: String = "Upper Case") -> JSON {
        let font = JSON.object(JSONObject(pairs: [
            ("version", .int(1)), ("name", .string("Titillium Web")), ("style", .string(style)), ("height", .double(size))
        ]))
        return .object(JSONObject(pairs: [
            ("version", .int(1)), ("font", font), ("colour", .string(colour.argbString)),
            ("justification", .string(justification)), ("case", .string(textCase))
        ]))
    }
}

// MARK: - Library types

nonisolated enum LibraryCategory: String, CaseIterable, Identifiable, Sendable {
    case knobs = "Knobs", faders = "Faders & Sliders", buttons = "Buttons & Radio", overlays = "Overlays", panels = "Panels & Pages", text = "Text",
         displays = "Displays & Envelopes"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overlays: "square.on.square"
        case .knobs: "dial.medium"
        case .faders: "slider.vertical.3"
        case .buttons: "switch.2"
        case .panels: "rectangle.on.rectangle"
        case .text: "textformat"
        case .displays: "waveform.path"
        }
    }
}

nonisolated struct LibraryOptions: Sendable {
    var origin: CGPoint = CGPoint(x: 40, y: 40)
    var parameter: Int?
    /// Radio captions, at most three characters each.
    var captions: [String] = ["Sin", "Saw", "Sqr", "Pul"]
    /// The full choice names (kept in replacementStrings for the data wheel and overlays).
    var fullNames: [String] = []
    var bipolar = false
    var frames = 127
    var knobSize = 96
    var knobStyle: KnobStyle = .flat
    /// The parameters of the second, third… part, for items that bind several (`LibraryItem.parameterCount`).
    /// Missing ones follow `parameter` in index order.
    var moreParameters: [Int] = []
    /// Header bar, tab bar and section panel texts.
    var title = ""
    var subtitle = ""
    var tabs: [String] = []
    /// Which tab of a tab bar is lit (0-based).
    var litTab = 0

    /// The parameter of part `n` (0 = `parameter`).
    func parameter(forPart n: Int) -> Int? {
        guard n > 0 else { return parameter }
        if moreParameters.indices.contains(n - 1) { return moreParameters[n - 1] }
        return parameter.map { $0 + n }
    }
}

nonisolated struct GeneratedComponent: Sendable {
    /// Relative path inside the skin folder → PNG data.
    var assets: [String: Data] = [:]
    var entries: [JSON] = []
    /// pageData.replacementStrings additions ({"key","value"} pairs).
    var replacementStrings: [JSON] = []
    /// Shared component definitions to add to pageData.componentDefinitions ({"key","value"} pairs).
    var definitions: [JSON] = []
    var bounds: CGRect = .zero
}

nonisolated struct LibraryItem: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let category: LibraryCategory
    let symbol: String
    /// Number of radio segments, when this is a radio group.
    var segments: Int? = nil
    /// Needs a parameter to bind to.
    var bindsParameter = true
    /// How many parameters it binds, one per part (a button bank's buttons).
    var parameterCount = 1
    let make: @Sendable (Theme, LibraryOptions) -> GeneratedComponent?
    let preview: @Sendable (Theme) -> CGImage?
}

// MARK: - Catalog

nonisolated enum ComponentLibrary {

    static func slug(_ theme: Theme) -> String { theme.id + "-" + theme.accent.argbString.suffix(6) }

    static let items: [LibraryItem] = knobItems + faderItems + buttonItems + stepperItems + overlayItems + panelItems + textItems + displayItems + screenItems + layoutItems

    static func items(in category: LibraryCategory) -> [LibraryItem] { items.filter { $0.category == category } }

    // MARK: Knobs

    private static var knobItems: [LibraryItem] {
        KnobStyle.allCases.map { style in
            LibraryItem(
                id: "knob-\(style.rawValue)", title: style.title,
                subtitle: "Film-strip knob, \(style == .arc ? "the all-rounder" : style == .cap ? "big and tactile" : style == .ring ? "minimal halo" : style == .flat ? "thick arc, plain cap" : "tick scale and knurling")",
                category: .knobs, symbol: "dial.medium",
                make: { theme, options in
                    let size = options.knobSize
                    guard let strip = AssetRenderer.knobStrip(theme: theme, style: style, size: size, frames: options.frames, bipolar: options.bipolar),
                          let png = AssetRenderer.png(strip) else { return nil }
                    let path = "studio/knob-\(style.rawValue)\(options.bipolar ? "-bi" : "")-\(slug(theme))-\(size)x\(options.frames).png"
                    let rect = CGRect(x: options.origin.x, y: options.origin.y, width: CGFloat(size), height: CGFloat(size))
                    let data = JSON.object(JSONObject(pairs: [
                        ("version", .int(3)), ("knobType", .string("FilmStrip")), ("filmStrip", .string(path)),
                        ("numFrames", .int(options.frames)), ("invert", .bool(false)),
                        ("dragOrientation", .string("Vertical")), ("handleName", .string("Data"))
                    ]))
                    return GeneratedComponent(
                        assets: [path: png],
                        entries: [EntryBuilder.entry(name: "\(style.title) knob", type: "Knob", data: data, rect: rect, parameter: options.parameter)],
                        bounds: rect)
                },
                preview: { theme in
                    AssetRenderer.knobFrame(theme: theme, style: style, size: 128, t: 0.68, bipolar: false)
                })
        }
    }

    // MARK: Faders

    private static var faderItems: [LibraryItem] {
        func fader(vertical: Bool) -> LibraryItem {
            LibraryItem(
                id: vertical ? "fader-vertical" : "fader-horizontal",
                title: vertical ? "Vertical Fader" : "Horizontal Fader",
                subtitle: "Grooved track with a gripped cap",
                category: .faders, symbol: vertical ? "slider.vertical.3" : "slider.horizontal.3",
                make: { theme, options in
                    let track = vertical ? CGSize(width: 64, height: 300) : CGSize(width: 300, height: 64)
                    let thumbSize = vertical ? CGSize(width: 56, height: 34) : CGSize(width: 34, height: 56)
                    guard let groove = AssetRenderer.png(AssetRenderer.faderGroove(theme: theme, size: track, vertical: vertical)),
                          let thumb = AssetRenderer.png(AssetRenderer.faderThumb(theme: theme, size: thumbSize, vertical: vertical)) else { return nil }
                    let tag = vertical ? "v" : "h"
                    let groovePath = "studio/fader-groove-\(tag)-\(slug(theme)).png"
                    let thumbPath = "studio/fader-thumb-\(tag)-\(slug(theme)).png"
                    let rect = CGRect(origin: options.origin, size: track)
                    let grooveEntry = EntryBuilder.entry(
                        name: "Fader groove",
                        type: "Image",
                        data: .object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                                        ("colour", .string("0")), ("image", .string(groovePath))])),
                        rect: rect, parameter: nil, focusable: false)
                    let sliderData = JSON.object(JSONObject(pairs: [
                        ("version", .int(4)), ("sliderType", .string("TrackAndThumb")),
                        ("direction", .string(vertical ? "Vertical" : "Horizontal")),
                        ("thumbImage", .string(thumbPath)), ("thumbTrackVisible", .bool(false)),
                        ("revealedImage", .string("")), ("revealType", .string("Normal")),
                        ("handleName", .string("Data"))
                    ]))
                    let slider = EntryBuilder.entry(name: "Fader", type: "Slider", data: sliderData, rect: rect, parameter: options.parameter)
                    return GeneratedComponent(assets: [groovePath: groove, thumbPath: thumb],
                                              entries: [grooveEntry, slider], bounds: rect)
                },
                preview: { theme in
                    let size = vertical ? CGSize(width: 64, height: 140) : CGSize(width: 140, height: 64)
                    return AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
                        if let g = AssetRenderer.faderGroove(theme: theme, size: size, vertical: vertical) {
                            ctx.draw(g, in: CGRect(origin: .zero, size: size))
                        }
                        let thumbSize = vertical ? CGSize(width: 56, height: 34) : CGSize(width: 34, height: 56)
                        if let t = AssetRenderer.faderThumb(theme: theme, size: thumbSize, vertical: vertical) {
                            let origin = vertical ? CGPoint(x: (size.width - thumbSize.width) / 2, y: size.height * 0.55)
                                                  : CGPoint(x: size.width * 0.55, y: (size.height - thumbSize.height) / 2)
                            ctx.draw(t, in: CGRect(origin: origin, size: thumbSize))
                        }
                    }
                })
        }

        let bars = LibraryItem(
            id: "bar-slider", title: "Colour Bar", subtitle: "Flat bar in theme colours — no artwork needed",
            category: .faders, symbol: "chart.bar.fill",
            make: { theme, options in
                let rect = CGRect(x: options.origin.x, y: options.origin.y, width: 64, height: 200)
                let data = JSON.object(JSONObject(pairs: [
                    ("version", .int(2)), ("sliderType", .string("ColourBar")), ("direction", .string("Vertical")),
                    ("backgroundColour", .string(theme.track.argbString)), ("outlineColour", .string(theme.panelEdge.argbString)),
                    ("valueColour", .string(theme.accent.argbString)), ("isBipolar", .bool(options.bipolar)),
                    ("handleName", .string("Data"))
                ]))
                return GeneratedComponent(
                    entries: [EntryBuilder.entry(name: "Colour bar", type: "Slider", data: data, rect: rect, parameter: options.parameter)],
                    bounds: rect)
            },
            preview: { theme in
                AssetRenderer.render(width: 64, height: 140) { ctx in
                    ctx.setFillColor(theme.track.cgColor); ctx.fill(CGRect(x: 12, y: 4, width: 40, height: 132))
                    ctx.setFillColor(theme.accent.cgColor); ctx.fill(CGRect(x: 12, y: 4, width: 40, height: 84))
                }
            })
        return [fader(vertical: true), fader(vertical: false), bars]
    }

    // MARK: Buttons & radio

    /// Height of the name and value rows above and below a button, so a button shows what it is and what it is set to.
    private static let captionHeight: CGFloat = 34

    /// A Name label above and a Value label below a button group of `width`, bound to the same parameter.
    private static func buttonCaptions(theme: Theme, origin: CGPoint, width: CGFloat, buttonHeight: CGFloat, parameter: Int?) -> [JSON] {
        func caption(_ kind: String, y: CGFloat, size: Double, colour: RGBA, style: String) -> JSON {
            let data = JSON.object(JSONObject(pairs: [
                ("version", .int(1)),
                ("textStyle", EntryBuilder.textStyle(size: size, colour: colour, style: style,
                                                      textCase: kind == "Name" ? "Upper Case" : "Original")),
                ("type", .string(kind)), ("handleName", .string("Data"))
            ]))
            return EntryBuilder.entry(name: kind == "Name" ? "Button name" : "Button value", type: "Label", data: data,
                                      rect: CGRect(x: origin.x, y: y, width: width, height: captionHeight),
                                      parameter: parameter, focusable: false)
        }
        return [
            caption("Name", y: origin.y, size: 24, colour: theme.textMuted, style: "SemiBold"),
            caption("Value", y: origin.y + captionHeight + buttonHeight, size: 28, colour: theme.text, style: "Bold")
        ]
    }

    private static var buttonItems: [LibraryItem] {
        let toggle = LibraryItem(
            id: "toggle-lamp", title: "Lamp Toggle", subtitle: "Pill with an LED; for on/off parameters",
            category: .buttons, symbol: "switch.2",
            make: { theme, options in
                let size = CGSize(width: 136, height: 64)
                let caption = options.captions.first.map { String($0.prefix(3)) }
                guard let on = AssetRenderer.png(AssetRenderer.lampButton(theme: theme, size: size, on: true, caption: caption)),
                      let off = AssetRenderer.png(AssetRenderer.lampButton(theme: theme, size: size, on: false, caption: caption)) else { return nil }
                let tag = "\(slug(theme))-\(caption ?? "")"
                let onPath = "studio/lamp-on-\(tag).png", offPath = "studio/lamp-off-\(tag).png"
                let rect = CGRect(x: options.origin.x, y: options.origin.y + captionHeight, width: size.width, height: size.height)
                let data = JSON.object(JSONObject(pairs: [
                    ("version", .int(2)), ("onImage", .string(onPath)), ("offImage", .string(offPath)),
                    ("buttonId", .int(1)), ("numButtonsInGroup", .int(1)), ("handleName", .string("Data")),
                    ("gestureBehaviour", .string("Instant"))
                ]))
                let captions = buttonCaptions(theme: theme, origin: options.origin, width: size.width, buttonHeight: size.height, parameter: options.parameter)
                return GeneratedComponent(assets: [onPath: on, offPath: off],
                                          entries: [EntryBuilder.entry(name: "Lamp toggle", type: "Button", data: data, rect: rect, parameter: options.parameter)] + captions,
                                          bounds: CGRect(origin: options.origin, size: CGSize(width: size.width, height: size.height + captionHeight * 2)))
            },
            preview: { theme in AssetRenderer.lampButton(theme: theme, size: CGSize(width: 136, height: 64), on: true, caption: "FX") })

        func radio(_ count: Int) -> LibraryItem {
            LibraryItem(
                id: "radio-\(count)", title: "Radio · \(count) segments",
                subtitle: "Segment buttons, captions of 3 characters at most",
                category: .buttons, symbol: "rectangle.split.\(count)x1", segments: count,
                make: { theme, options in
                    // The 3-character rule is enforced here, whatever the caller passes.
                    let captions = (0..<count).map { i -> String in
                        let raw = options.captions.indices.contains(i) ? options.captions[i] : "\(i + 1)"
                        return String(raw.prefix(RadioLabelRule.maxLength))
                    }
                    let size = CGSize(width: 96, height: 64)
                    var assets: [String: Data] = [:]
                    var entries: [JSON] = []
                    for i in 0..<count {
                        let position: SegmentPosition = count == 1 ? .single : (i == 0 ? .left : (i == count - 1 ? .right : .middle))
                        let tag = "\(slug(theme))-\(captions[i].lowercased())-\(String(describing: position))"
                        guard let on = AssetRenderer.png(AssetRenderer.segmentButton(theme: theme, size: size, caption: captions[i], on: true, position: position)),
                              let off = AssetRenderer.png(AssetRenderer.segmentButton(theme: theme, size: size, caption: captions[i], on: false, position: position)) else { return nil }
                        let onPath = "studio/seg-on-\(tag).png", offPath = "studio/seg-off-\(tag).png"
                        assets[onPath] = on; assets[offPath] = off
                        let rect = CGRect(x: options.origin.x + CGFloat(i) * size.width, y: options.origin.y + captionHeight, width: size.width, height: size.height)
                        let data = JSON.object(JSONObject(pairs: [
                            ("version", .int(2)), ("onImage", .string(onPath)), ("offImage", .string(offPath)),
                            ("buttonId", .int(i)), ("numButtonsInGroup", .int(count)), ("handleName", .string("Data")),
                            ("gestureBehaviour", .string("Instant"))
                        ]))
                        entries.append(EntryBuilder.entry(name: "Radio \(captions[i])", type: "Button", data: data, rect: rect, parameter: options.parameter))
                    }
                    var replacements: [JSON] = []
                    // Full names stay on the data wheel and overlays; only the buttons are short.
                    if let parameter = options.parameter, options.fullNames.count == count {
                        replacements.append(.object(JSONObject(pairs: [
                            ("key", .string("Parameter \(parameter)")),
                            ("value", .array(options.fullNames.map { .string($0) }))
                        ])))
                    }
                    let groupWidth = size.width * CGFloat(count)
                    entries += buttonCaptions(theme: theme, origin: options.origin, width: groupWidth, buttonHeight: size.height, parameter: options.parameter)
                    return GeneratedComponent(assets: assets, entries: entries, replacementStrings: replacements,
                                              bounds: CGRect(x: options.origin.x, y: options.origin.y, width: groupWidth, height: size.height + captionHeight * 2))
                },
                preview: { theme in
                    let labels = ["Sin", "Saw", "Sqr", "Pul"].prefix(count)
                    let size = CGSize(width: 96, height: 64)
                    return AssetRenderer.render(width: Int(size.width) * count, height: Int(size.height)) { ctx in
                        for (i, label) in labels.enumerated() {
                            let position: SegmentPosition = i == 0 ? .left : (i == count - 1 ? .right : .middle)
                            if let img = AssetRenderer.segmentButton(theme: theme, size: size, caption: label, on: i == 1, position: position) {
                                ctx.draw(img, in: CGRect(x: CGFloat(i) * size.width, y: 0, width: size.width, height: size.height))
                            }
                        }
                    }
                })
        }
        return [toggle] + ButtonShape.allCases.map(shapedToggle) + [radio(2), radio(3), radio(4), buttonBank, radioBank]
    }

    /// An on/off button drawn in one of the `ButtonShape`s, laid out like the lamp toggle.
    private static func shapedToggle(_ shape: ButtonShape) -> LibraryItem {
        LibraryItem(
            id: "button-\(shape.rawValue)", title: shape.title, subtitle: shape.subtitle,
            category: .buttons, symbol: shape.symbol,
            make: { theme, options in
                let size = shape.size
                let caption = shape.hasCaption ? options.captions.first.map { String($0.prefix(3)) } : nil
                guard let on = AssetRenderer.png(AssetRenderer.shapedButton(shape, theme: theme, on: true, caption: caption)),
                      let off = AssetRenderer.png(AssetRenderer.shapedButton(shape, theme: theme, on: false, caption: caption)) else { return nil }
                let tag = "\(shape.rawValue)-\(slug(theme))-\(caption ?? "")"
                let onPath = "studio/btn-on-\(tag).png", offPath = "studio/btn-off-\(tag).png"
                let rect = CGRect(x: options.origin.x, y: options.origin.y + captionHeight, width: size.width, height: size.height)
                let data = JSON.object(JSONObject(pairs: [
                    ("version", .int(2)), ("onImage", .string(onPath)), ("offImage", .string(offPath)),
                    ("buttonId", .int(1)), ("numButtonsInGroup", .int(1)), ("handleName", .string("Data")),
                    ("gestureBehaviour", .string("Instant"))
                ]))
                let captions = buttonCaptions(theme: theme, origin: options.origin, width: size.width, buttonHeight: size.height, parameter: options.parameter)
                return GeneratedComponent(
                    assets: [onPath: on, offPath: off],
                    entries: [EntryBuilder.entry(name: shape.title, type: "Button", data: data, rect: rect, parameter: options.parameter)] + captions,
                    bounds: CGRect(origin: options.origin, size: CGSize(width: size.width, height: size.height + captionHeight * 2)))
            },
            preview: { theme in AssetRenderer.shapedButton(shape, theme: theme, on: true, caption: "FX") })
    }

    // MARK: Panels & pages

    private static var panelItems: [LibraryItem] {
        let card = LibraryItem(
            id: "panel-card", title: "Panel Card", subtitle: "Rounded section behind a group of four",
            category: .panels, symbol: "rectangle.on.rectangle", bindsParameter: false,
            make: { theme, options in
                let size = CGSize(width: 300, height: 380)
                guard let png = AssetRenderer.png(AssetRenderer.panelCard(theme: theme, size: size, title: nil)) else { return nil }
                let path = "studio/panel-\(slug(theme))-\(Int(size.width))x\(Int(size.height)).png"
                let rect = CGRect(origin: options.origin, size: size)
                let data = JSON.object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                                         ("colour", .string("0")), ("image", .string(path))]))
                return GeneratedComponent(assets: [path: png],
                                          entries: [EntryBuilder.entry(name: "Panel", type: "Image", data: data, rect: rect, parameter: nil, focusable: false)],
                                          bounds: rect)
            },
            preview: { theme in AssetRenderer.panelCard(theme: theme, size: CGSize(width: 150, height: 110), title: "Filter") })

        let page = LibraryItem(
            id: "page-background", title: "Page Background", subtitle: "Full-tab wash in the theme's page colour",
            category: .panels, symbol: "photo.fill", bindsParameter: false,
            make: { theme, options in
                guard let png = AssetRenderer.png(AssetRenderer.pageBackground(theme: theme, size: MPCScreen.tabArea.size)) else { return nil }
                let path = "studio/page-\(slug(theme)).png"
                let data = JSON.object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                                         ("colour", .string(theme.page.argbString)), ("image", .string(path))]))
                return GeneratedComponent(assets: [path: png],
                                          entries: [EntryBuilder.entry(name: "Page background", type: "Image", data: data,
                                                                       rect: MPCScreen.tabArea, parameter: nil, focusable: false)],
                                          bounds: MPCScreen.tabArea)
            },
            preview: { theme in AssetRenderer.pageBackground(theme: theme, size: CGSize(width: 160, height: 100)) })
        return [card, page]
    }

    // MARK: Text

    private static var textItems: [LibraryItem] {
        func label(_ kind: String, title: String, subtitle: String, size: Double, muted: Bool) -> LibraryItem {
            LibraryItem(
                id: "label-\(kind.lowercased())", title: title, subtitle: subtitle,
                category: .text, symbol: "textformat",
                make: { theme, options in
                    // docs/ui-design.md: touch text at least 22 px, 4.5:1 contrast.
                    let rect = CGRect(x: options.origin.x, y: options.origin.y, width: 200, height: 34)
                    let data = JSON.object(JSONObject(pairs: [
                        ("version", .int(1)),
                        ("textStyle", EntryBuilder.textStyle(size: max(22, size), colour: muted ? theme.textMuted : theme.text,
                                                              style: muted ? "SemiBold" : "Bold",
                                                              textCase: kind == "Name" ? "Upper Case" : "Original")),
                        ("type", .string(kind)), ("handleName", .string("Data"))
                    ]))
                    return GeneratedComponent(
                        entries: [EntryBuilder.entry(name: "\(title)", type: "Label", data: data, rect: rect,
                                                     parameter: options.parameter, focusable: false)],
                        bounds: rect)
                },
                preview: { theme in
                    AssetRenderer.render(width: 200, height: 48) { ctx in
                        AssetRenderer.drawText(ctx, kind == "Name" ? "CUTOFF" : "4.2 kHz", in: CGRect(x: 0, y: 0, width: 200, height: 48),
                                               size: size, colour: muted ? theme.textMuted : theme.text, weight: "HelveticaNeue-Medium")
                    }
                })
        }
        return [
            label("Name", title: "Parameter Name", subtitle: "Muted caps caption", size: 24, muted: true),
            label("Value", title: "Value Readout", subtitle: "Bright current value", size: 28, muted: false)
        ]
    }
}
