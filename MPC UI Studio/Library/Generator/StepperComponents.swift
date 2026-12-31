//
//  StepperComponents.swift
//  MPC UI Studio
//
//  A combobox with a stepping slider: the field on top shows the current choice and opens the menu overlay
//  (double tap or Enter); the horizontal slider below it is bound to the same parameter, so dragging it
//  walks through the choices. Everything is skin-side: no extra parameters and no plugin code.
//

import CoreGraphics
import Foundation

nonisolated extension ComponentLibrary {

    static var stepperItems: [LibraryItem] {
        [LibraryItem(
            id: "combobox-slider", title: "Combobox with slider",
            subtitle: "Choice field on top (double tap opens the list), a stepping slider below. Fills the whole slot",
            category: .buttons, symbol: "slider.horizontal.below.rectangle",
            make: { theme, options in makeStepper(theme: theme, options: options) },
            preview: { theme in stepperPreview(theme: theme) })]
    }

    /// One slot (the focus and card size). The field and the slider are a little narrower, centred in it.
    static let stepperSize = CGSize(width: 278, height: 107)
    private static let partWidth: CGFloat = 270
    private static let fieldHeight: CGFloat = 50
    private static let labelHeight: CGFloat = 45
    private static let sliderHeight: CGFloat = 50
    private static var partX: CGFloat { (stepperSize.width - partWidth) / 2 }
    private static var sliderY: CGFloat { stepperSize.height - sliderHeight - 2 }

    private static func makeStepper(theme: Theme, options: LibraryOptions) -> GeneratedComponent? {
        let size = stepperSize
        let fieldSize = CGSize(width: partWidth, height: fieldHeight)
        let cardSize = size
        let trackSize = CGSize(width: partWidth, height: sliderHeight)
        let thumbSize = CGSize(width: 30, height: sliderHeight)
        let tag = slug(theme)

        guard let field = AssetRenderer.png(AssetRenderer.comboField(theme: theme, size: fieldSize)),
              let groove = AssetRenderer.png(AssetRenderer.faderGroove(theme: theme, size: trackSize, vertical: false)),
              let thumb = AssetRenderer.png(AssetRenderer.faderThumb(theme: theme, size: thumbSize, vertical: false))
        else { return nil }

        let fieldPath = "studio/combo-field-\(tag)-\(Int(partWidth)).png"
        let groovePath = "studio/combo-groove-\(tag)-\(Int(partWidth)).png"
        let thumbPath = "studio/combo-thumb-\(tag).png"

        // The combobox itself: a shared control (field picture + value text) that opens the menu overlay.
        let overlayKey = overlayDefinitionKey(menu: true, bipolar: false)
        let controlKey = "studio combobox flat \(tag)"
        let fieldImage = EntryBuilder.entry(
            name: "field", type: "Image",
            data: .object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                             ("colour", .string("0")), ("image", .string(fieldPath))])),
            rect: CGRect(origin: CGPoint(x: partX, y: 0), size: fieldSize), parameter: nil, focusable: false)
        let focus: JSON = {
            var entry = EntryBuilder.entry(
                name: "focus", type: "Focus",
                data: .object(JSONObject(pairs: [
                    ("version", .int(1)), ("backgroundColour", .string("19ffffff")),
                    ("outlineColour", .string(theme.accent.argbString)),
                    ("backgroundInset", .double(2)), ("outlineThickness", .double(2))])),
                rect: CGRect(origin: .zero, size: cardSize), parameter: nil, focusable: false)
            entry.setValue(.string("WhenFocussed"), at: [.key("bounds"), .key("whenVisible")])
            return entry
        }()
        let value = EntryBuilder.entry(
            name: "value", type: "Label",
            data: .object(JSONObject(pairs: [
                ("version", .int(1)),
                ("textStyle", EntryBuilder.textStyle(size: 30, colour: theme.text, style: "SemiBold",
                                                     justification: "horizontallyCentred verticallyCentred", textCase: "Original")),
                ("type", .string("Value")), ("handleName", .string("Data"))])),
            rect: CGRect(x: partX + 8, y: (fieldHeight - labelHeight) / 2, width: partWidth - 44, height: labelHeight), parameter: nil, focusable: false)
        let controlDefinition = JSON.object(JSONObject(pairs: [
            ("version", .int(2)),
            ("actions", .array([
                action("Mouse Down", handler: "Q-Link", additional: ""),
                action("Double Click", handler: "Show Overlay", additional: overlayKey),
                action("Enter Pressed", handler: "Show Overlay", additional: overlayKey)
            ])),
            ("backgroundData", transparentBackground()),
            ("ignoreMousePresses", .bool(false)), ("disableCoarseDataWheel", .bool(false)),
            ("componentsData", .array([fieldImage, focus, value]))
        ]))

        let origin = options.origin
        let combo = EntryBuilder.entry(
            name: "Combobox", type: controlKey,
            // "Data", like every other control: with "Invalid" the MPC hides the whole combobox.
            data: .object(JSONObject(pairs: [("version", .int(1)), ("handleName", .string("Data"))])),
            rect: CGRect(origin: origin, size: cardSize), parameter: options.parameter)

        // A groove and a slider on the same parameter: dragging steps through the choices.
        let trackRect = CGRect(x: origin.x + partX, y: origin.y + sliderY, width: trackSize.width, height: trackSize.height)
        let grooveEntry = EntryBuilder.entry(
            name: "Step groove", type: "Image",
            data: .object(JSONObject(pairs: [("version", .int(2)), ("imageType", .string("Regular")),
                                             ("colour", .string("0")), ("image", .string(groovePath))])),
            rect: trackRect, parameter: nil, focusable: false)
        let sliderData = JSON.object(JSONObject(pairs: [
            ("version", .int(4)), ("sliderType", .string("TrackAndThumb")), ("direction", .string("Horizontal")),
            ("thumbImage", .string(thumbPath)), ("thumbTrackVisible", .bool(false)),
            ("revealedImage", .string("")), ("revealType", .string("Normal")), ("handleName", .string("Data"))
        ]))
        let slider = EntryBuilder.entry(name: "Step slider", type: "Slider", data: sliderData,
                                        rect: trackRect, parameter: options.parameter)

        var replacements: [JSON] = []
        if let parameter = options.parameter, !options.fullNames.isEmpty {
            replacements.append(.object(JSONObject(pairs: [
                ("key", .string("Parameter \(parameter)")), ("value", .array(options.fullNames.map { .string($0) }))
            ])))
        }
        return GeneratedComponent(
            assets: [fieldPath: field, groovePath: groove, thumbPath: thumb],
            entries: [combo, grooveEntry, slider], replacementStrings: replacements,
            definitions: [definitionPair(controlKey, controlDefinition),
                          definitionPair(overlayKey, overlayDefinition(menu: true, bipolar: false, background: theme.page.withAlpha(1).argbString))],
            bounds: CGRect(origin: origin, size: size))
    }

    private static func stepperPreview(theme: Theme) -> CGImage? {
        let size = stepperSize
        return AssetRenderer.render(width: Int(size.width), height: Int(size.height)) { ctx in
            // CGContext origin is bottom-left: the field is the top strip, the slider the bottom one.
            let fieldRect = CGRect(x: partX, y: size.height - fieldHeight, width: partWidth, height: fieldHeight)
            if let f = AssetRenderer.comboField(theme: theme, size: fieldRect.size) { ctx.draw(f, in: fieldRect) }
            AssetRenderer.drawText(ctx, "Factory", in: fieldRect.insetBy(dx: 12, dy: 0).offsetBy(dx: -14, dy: 0), size: 26, colour: theme.text)
            let track = CGRect(x: partX, y: size.height - sliderY - sliderHeight, width: partWidth, height: sliderHeight)
            if let g = AssetRenderer.faderGroove(theme: theme, size: track.size, vertical: false) { ctx.draw(g, in: track) }
            if let t = AssetRenderer.faderThumb(theme: theme, size: CGSize(width: 30, height: sliderHeight), vertical: false) {
                ctx.draw(t, in: CGRect(x: track.minX + partWidth * 0.4, y: track.minY, width: 30, height: sliderHeight))
            }
        }
    }
}
