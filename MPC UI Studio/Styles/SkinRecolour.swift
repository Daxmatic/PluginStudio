//
//  SkinRecolour.swift
//  MPC UI Studio
//
//  One-click recolour: maps every colour a skin defines onto a theme by role.
//  Page backgrounds become the theme's page colour, label text becomes the
//  theme's text or name colour, bars and focus rings take the accent, and any
//  other saturated colour (lines, fills, handles) takes the accent too.
//  Neutral colours with no clear role (shadows, dividers) are left alone.
//
//  Artwork (PNG files) is not touched: recolouring pictures needs the picture
//  re-rendered, which only works for components this studio generated.
//

import Foundation

nonisolated enum SkinRecolour {

    struct Result {
        var json: JSON
        /// How many colour values were changed, by what they were.
        var backgrounds = 0
        var text = 0
        var accents = 0
        var other = 0
        var total: Int { backgrounds + text + accents + other }
    }

    static func recoloured(_ root: JSON, to theme: Theme) -> Result {
        var result = Result(json: root)
        var counter = Counter()
        result.json = walk(root, key: nil, context: Context(), theme: theme, counter: &counter)
        result.backgrounds = counter.backgrounds
        result.text = counter.text
        result.accents = counter.accents
        result.other = counter.other
        return result
    }

    // MARK: Walk

    private struct Counter { var backgrounds = 0, text = 0, accents = 0, other = 0 }

    private struct Context {
        var widgetType: String?
        var labelKind: String?
        var inBackground = false
    }

    private static func walk(_ json: JSON, key: String?, context: Context, theme: Theme, counter: inout Counter) -> JSON {
        switch json {
        case .string(let value):
            guard let key, key.lowercased().hasSuffix("colour"),
                  let replacement = replacement(for: value, key: key, context: context, theme: theme, counter: &counter)
            else { return json }
            return .string(replacement)

        case .array(let items):
            return .array(items.map { walk($0, key: nil, context: context, theme: theme, counter: &counter) })

        case .object(let object):
            var inner = context
            // A widget: remember its type (and, for labels, whether it shows a name or a value).
            if let type = object["type"]?.stringValue, let data = object["data"], object["name"] != nil {
                inner.widgetType = type
                inner.labelKind = type == "Label" ? data["type"]?.stringValue : nil
            }
            return .object(JSONObject(object.members.map { member in
                var next = inner
                if member.key == "backgroundData" { next.inBackground = true }
                return JSONObject.Member(
                    key: member.key,
                    value: walk(member.value, key: member.key, context: next, theme: theme, counter: &counter))
            }))

        default:
            return json
        }
    }

    // MARK: Roles

    private static func replacement(for value: String, key: String, context: Context, theme: Theme, counter: inout Counter) -> String? {
        guard value.count == 8, let colour = RGBA.fromARGB(value), colour.a > 0.02 else { return nil }
        let lower = key.lowercased()

        // Tab and component backgrounds.
        if context.inBackground, lower == "colour" {
            counter.backgrounds += 1
            return theme.page.argbString
        }

        // Flat colour-bar sliders.
        if context.widgetType == "Slider" {
            switch lower {
            case "backgroundcolour": counter.other += 1; return theme.track.argbString
            case "outlinecolour": counter.other += 1; return theme.panelEdge.argbString
            case "valuecolour": counter.accents += 1; return theme.accent.argbString
            default: break
            }
        }

        // Text.
        if context.widgetType == "Label", lower == "colour" {
            if isSaturated(colour) { counter.accents += 1; return withAlpha(theme.accent, of: colour) }
            counter.text += 1
            return (context.labelKind == "Name" ? theme.textMuted : theme.text).argbString
        }

        // Focus rings and anything else that is clearly an accent colour.
        if context.widgetType == "Focus", lower == "outlinecolour" {
            counter.accents += 1
            return withAlpha(theme.accent, of: colour)
        }
        if isSaturated(colour) {
            counter.accents += 1
            return withAlpha(theme.accent, of: colour)
        }
        return nil
    }

    /// HSV saturation above a third on a colour that is not nearly black.
    static func isSaturated(_ c: RGBA) -> Bool {
        let high = max(c.r, c.g, c.b), low = min(c.r, c.g, c.b)
        return high > 0.15 && (high - low) / high > 0.35
    }

    /// The accent, keeping the original transparency so glows and fills stay soft.
    private static func withAlpha(_ accent: RGBA, of original: RGBA) -> String {
        RGBA(r: accent.r, g: accent.g, b: accent.b, a: original.a).argbString
    }
}
