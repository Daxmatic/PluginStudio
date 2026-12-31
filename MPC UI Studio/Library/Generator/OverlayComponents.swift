//
//  OverlayComponents.swift
//  MPC UI Studio
//
//  Controls that open the MPC's full-screen editors: a knob that opens the
//  knob overlay, and a knob that opens the menu overlay (the replacement for
//  radio buttons whose labels would not fit in three characters).
//
//  Built the way docs/ui-reference.md §6.9 describes: a shared control
//  definition (focus ring + film-strip knob + name + value, with Q-Link and
//  Show Overlay actions) and a shared full-screen overlay definition.  Both
//  are added to pageData.componentDefinitions; the library entry is a small
//  container that references the control and maps its "Data" handle.
//

import CoreGraphics
import Foundation

nonisolated extension ComponentLibrary {

    static var overlayItems: [LibraryItem] { [overlayControl(menu: false), overlayControl(menu: true)] }

    // MARK: Item

    private static func overlayControl(menu: Bool) -> LibraryItem {
        LibraryItem(
            id: menu ? "overlay-menu" : "overlay-knob",
            title: menu ? "Knob + Menu Overlay" : "Knob + Knob Overlay",
            subtitle: menu ? "Tap to pick from a full-screen list. For long or many choices"
                           : "Double-tap opens the big value editor",
            category: .overlays, symbol: menu ? "list.bullet.rectangle" : "dial.high",
            make: { theme, options in make(menu: menu, theme: theme, options: options) },
            preview: { theme in preview(menu: menu, theme: theme) })
    }

    // MARK: Make

    private static func make(menu: Bool, theme: Theme, options: LibraryOptions) -> GeneratedComponent? {
        let size = options.knobSize
        let style = options.knobStyle
        guard let strip = AssetRenderer.knobStrip(theme: theme, style: style, size: size, frames: options.frames, bipolar: options.bipolar),
              let png = AssetRenderer.png(strip) else { return nil }

        // Same artwork path as the plain library knob, so the two share a file.
        let stripPath = "studio/knob-\(style.rawValue)\(options.bipolar ? "-bi" : "")-\(slug(theme))-\(size)x\(options.frames).png"

        let height = CGFloat(max(107, size + 16))
        let width = CGFloat(size + 190)
        let overlayKey = overlayDefinitionKey(menu: menu, bipolar: options.bipolar)
        let controlKey = "studio \(menu ? "menu" : "knob") control \(style.rawValue)\(options.bipolar ? " bi" : "") \(size) \(slug(theme))"

        // Children of the control definition (positions relative to the control).
        let focus = {
            var entry = EntryBuilder.entry(
                name: "focus", type: "Focus",
                data: .object(JSONObject(pairs: [
                    ("version", .int(1)), ("backgroundColour", .string("19ffffff")),
                    ("outlineColour", .string(theme.accent.argbString)),
                    ("backgroundInset", .double(4)), ("outlineThickness", .double(2))])),
                rect: CGRect(x: 0, y: 0, width: width, height: height), parameter: nil, focusable: false)
            entry.setValue(.string("WhenFocussed"), at: [.key("bounds"), .key("whenVisible")])
            return entry
        }()
        let knobData = JSON.object(JSONObject(pairs: [
            ("version", .int(3)), ("knobType", .string("FilmStrip")), ("filmStrip", .string(stripPath)),
            ("numFrames", .int(options.frames)), ("invert", .bool(false)),
            ("dragOrientation", .string("Vertical")), ("handleName", .string("Data"))
        ]))
        let knob = EntryBuilder.entry(
            name: "knob", type: "Knob", data: knobData,
            rect: CGRect(x: 12, y: (height - CGFloat(size)) / 2, width: CGFloat(size), height: CGFloat(size)),
            parameter: nil, focusable: false)

        let labelX = CGFloat(size) + 26
        let labelWidth = width - labelX - 8
        func label(_ name: String, kind: String, y: CGFloat, size textSize: Double, colour: RGBA, weight: String, caps: String) -> JSON {
            EntryBuilder.entry(
                name: name, type: "Label",
                data: .object(JSONObject(pairs: [
                    ("version", .int(1)),
                    ("textStyle", EntryBuilder.textStyle(size: textSize, colour: colour, style: weight,
                                                         justification: "left verticallyCentred", textCase: caps)),
                    ("type", .string(kind)), ("handleName", .string("Data"))])),
                rect: CGRect(x: labelX, y: y, width: labelWidth, height: 38), parameter: nil, focusable: false)
        }
        let nameLabel = label("name", kind: "Name", y: height / 2 - 40, size: 24, colour: theme.textMuted, weight: "SemiBold", caps: "Upper Case")
        let valueLabel = label("value", kind: "Value", y: height / 2 + 2, size: 28, colour: theme.text, weight: "Bold", caps: "Original")

        let controlDefinition = JSON.object(JSONObject(pairs: [
            ("version", .int(2)),
            ("actions", .array([
                action("Mouse Down", handler: "Q-Link", additional: ""),
                action("Double Click", handler: "Show Overlay", additional: overlayKey),
                action("Enter Pressed", handler: "Show Overlay", additional: overlayKey)
            ])),
            ("backgroundData", transparentBackground()),
            ("ignoreMousePresses", .bool(false)),
            ("disableCoarseDataWheel", .bool(false)),
            ("componentsData", .array([focus, knob, nameLabel, valueLabel]))
        ]))

        let rect = CGRect(origin: options.origin, size: CGSize(width: width, height: height))
        let container = EntryBuilder.entry(
            name: menu ? "Knob + menu overlay" : "Knob + overlay", type: controlKey,
            // "Data", like every other control: with "Invalid" the control does not show.
            data: .object(JSONObject(pairs: [("version", .int(1)), ("handleName", .string("Data"))])),
            rect: rect, parameter: options.parameter)

        var replacements: [JSON] = []
        if menu, let parameter = options.parameter, !options.fullNames.isEmpty {
            replacements.append(.object(JSONObject(pairs: [
                ("key", .string("Parameter \(parameter)")),
                ("value", .array(options.fullNames.map { .string($0) }))
            ])))
        }

        return GeneratedComponent(
            assets: [stripPath: png], entries: [container], replacementStrings: replacements,
            definitions: [
                definitionPair(controlKey, controlDefinition),
                definitionPair(overlayKey, overlayDefinition(menu: menu, bipolar: options.bipolar, background: theme.page.withAlpha(1).argbString))
            ],
            bounds: rect)
    }

    // MARK: Definitions

    /// The menu uses the SDK's own name, "menu overlay": the MPC desktop shows no other overlay, and a skin that
    /// already has one (every SDK skin does) shares it.
    static let menuOverlayKey = "menu overlay"
    /// The name earlier versions used for the menu overlay; its list stayed empty on the MPC.
    static let legacyMenuOverlayKey = "studio menu overlay"

    static func overlayDefinitionKey(menu: Bool, bipolar: Bool) -> String {
        menu ? menuOverlayKey : (bipolar ? "studio knob overlay bipolar" : "studio knob overlay")
    }

    /// The full-screen overlay and its one overlay widget. The menu matches the SDK's exactly (an opaque page-colour
    /// background, the widget not taking hardware focus); the knob overlay stays transparent and click-through.
    /// The overlay widget keeps its two consecutive "version" keys (docs §1.8).
    static func overlayDefinition(menu: Bool, bipolar: Bool, background: String = "ff000000") -> JSON {
        let focusLost = JSON.array([.object(JSONObject(pairs: [
            ("version", .int(1)), ("onAction", .string("Focus Lost")), ("handler", .string("Focus Lost")),
            ("handleName", .string("Focus Lost")), ("additionalData", .string(""))
        ]))])
        let data: JSON
        if menu {
            data = .object(JSONObject(pairs: [
                ("version", .int(1)), ("version", .int(1)), ("actions", focusLost),
                ("withNumbers", .bool(false)), ("handleName", .string("Data"))
            ]))
        } else {
            data = .object(JSONObject(pairs: [
                ("version", .int(2)), ("version", .int(1)), ("actions", focusLost),
                ("overlayType", .string("Knob With Header")), ("scaleType", .string("Linear")),
                ("polarityType", .string(bipolar ? "Bipolar" : "Unipolar")), ("showMinusSign", .bool(true)),
                ("handleName", .string("Data"))
            ]))
        }
        let widget = EntryBuilder.entry(
            name: "overlay", type: menu ? "MenuOverlay" : "KnobOverlay", data: data,
            rect: CGRect(x: 0, y: 0, width: 1280, height: 800), parameter: nil, focusable: !menu)
        return .object(JSONObject(pairs: [
            ("version", .int(2)), ("actions", .array([])),
            ("backgroundData", menu ? solidBackground(background) : transparentBackground()),
            ("ignoreMousePresses", .bool(true)), ("disableCoarseDataWheel", .bool(false)),
            ("componentsData", .array([widget]))
        ]))
    }

    static func definitionPair(_ key: String, _ value: JSON) -> JSON {
        .object(JSONObject(pairs: [("key", .string(key)), ("value", value)]))
    }

    /// A control action. A menu overlay is opened with an empty handle, like Akai's own skins do: with "Data"
    /// the MPC ticks the current choice but lists no names.
    static func action(_ trigger: String, handler: String, additional: String) -> JSON {
        let handle = handler == "Show Overlay" && additional == menuOverlayKey ? "" : "Data"
        return .object(JSONObject(pairs: [
            ("version", .int(1)), ("onAction", .string(trigger)), ("handler", .string(handler)),
            ("handleName", .string(handle)), ("additionalData", .string(additional))
        ]))
    }

    static func solidBackground(_ argb: String) -> JSON {
        let state = JSON.object(JSONObject(pairs: [("version", .int(1)), ("colour", .string(argb)), ("image", .string(""))]))
        return .object(JSONObject(pairs: [("version", .int(1)), ("focussed", state), ("unfocussed", state)]))
    }

    static func transparentBackground() -> JSON {
        let state = JSON.object(JSONObject(pairs: [("version", .int(1)), ("colour", .string("0")), ("image", .string(""))]))
        return .object(JSONObject(pairs: [("version", .int(1)), ("focussed", state), ("unfocussed", state)]))
    }

    // MARK: Preview

    private static func preview(menu: Bool, theme: Theme) -> CGImage? {
        let size = CGSize(width: 220, height: 80)
        return AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            if let knob = AssetRenderer.knobFrame(theme: theme, style: .arc, size: 64, t: 0.62, bipolar: false) {
                ctx.draw(knob, in: CGRect(x: 6, y: 8, width: 64, height: 64))
            }
            AssetRenderer.drawText(ctx, menu ? "WAVE" : "CUTOFF", in: CGRect(x: 80, y: 42, width: 136, height: 26),
                                   size: 15, colour: theme.textMuted, weight: "HelveticaNeue-Medium")
            AssetRenderer.drawText(ctx, menu ? "Sawtooth" : "4.2 kHz", in: CGRect(x: 80, y: 14, width: 136, height: 28),
                                   size: 20, colour: theme.text, weight: "HelveticaNeue-Bold")
        }
    }
}
