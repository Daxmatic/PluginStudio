//
//  Theme.swift
//  MPC UI Studio
//
//  Colour themes for the generated component library.  Two launch themes:
//  "Ink on Paper" (dark controls on a light page) and "Glow on Night"
//  (light controls on a dark page).  Accents can be swapped per plugin.
//

import CoreGraphics
import Foundation

nonisolated struct RGBA: Hashable, Sendable {
    var r: Double, g: Double, b: Double, a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }

    /// 0xRRGGBB
    init(_ hex: UInt32, alpha: Double = 1) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255,
                  b: Double(hex & 0xFF) / 255, a: alpha)
    }

    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    func withAlpha(_ alpha: Double) -> RGBA { RGBA(r: r, g: g, b: b, a: alpha) }

    func mixed(with other: RGBA, _ t: Double) -> RGBA {
        RGBA(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t, a: a + (other.a - a) * t)
    }

    /// "AARRGGBB" as used by the MPC's JSON.
    var argbString: String {
        func byte(_ v: Double) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "%02x%02x%02x%02x", byte(a), byte(r), byte(g), byte(b))
    }

    /// WCAG relative luminance.
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio between two colours (1...21).
    static func contrast(_ x: RGBA, _ y: RGBA) -> Double {
        let a = x.luminance, b = y.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Parse the MPC's "AARRGGBB" strings. "0" and "" are fully transparent black.
    static func fromARGB(_ hex: String?) -> RGBA? {
        guard let hex else { return nil }
        if hex == "0" || hex.isEmpty { return RGBA(r: 0, g: 0, b: 0, a: 0) }
        guard hex.count == 8, let v = UInt32(hex, radix: 16) else { return nil }
        return RGBA(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255,
                    b: Double(v & 0xFF) / 255, a: Double((v >> 24) & 0xFF) / 255)
    }

    /// This colour composited over an opaque background, which is what the eye (and WCAG) compare.
    func over(_ background: RGBA) -> RGBA {
        RGBA(r: r * a + background.r * (1 - a), g: g * a + background.g * (1 - a), b: b * a + background.b * (1 - a), a: 1)
    }

    /// Straight-line distance in RGB, for "nearest colour" decisions.
    func distance(to other: RGBA) -> Double {
        let dr = r - other.r, dg = g - other.g, db = b - other.b
        return (dr * dr + dg * dg + db * db).squareRoot()
    }
}

/// How well text reads on a background (docs/ui-design.md asks for 4.5:1).
nonisolated enum ContrastGrade {
    case fail, pass, excellent

    static let required = 4.5

    init(ratio: Double) {
        self = ratio >= 7 ? .excellent : (ratio >= Self.required ? .pass : .fail)
    }

    var isPassing: Bool { self != .fail }
}

nonisolated struct PaletteColour: Identifiable, Hashable, Sendable {
    var id: String { name + colour.argbString }
    var name: String
    let colour: RGBA
}

extension Theme {
    /// The colours text may use in this theme, with their role names. Near-duplicates are dropped.
    var textPalette: [PaletteColour] {
        let candidates = [
            PaletteColour(name: "Text", colour: text),
            PaletteColour(name: "Names", colour: textMuted),
            PaletteColour(name: "Accent", colour: accent),
            PaletteColour(name: "Cap", colour: capTop),
            PaletteColour(name: "Page", colour: page),
            PaletteColour(name: "Panel", colour: panel),
            PaletteColour(name: "White", colour: RGBA(0xFFFFFF)),
            PaletteColour(name: "Black", colour: RGBA(0x0B0B0D))
        ]
        var result: [PaletteColour] = []
        for c in candidates where !result.contains(where: { $0.colour.distance(to: c.colour) < 0.04 }) { result.append(c) }
        return result
    }

    /// The palette entry closest to `current` that still passes on `background`; failing that, the most readable one.
    func bestReadable(near current: RGBA, on background: RGBA, required: Double = ContrastGrade.required) -> PaletteColour? {
        let palette = textPalette
        let passing = palette.filter { RGBA.contrast($0.colour.over(background), background) >= required }
        if let best = passing.min(by: { $0.colour.distance(to: current) < $1.colour.distance(to: current) }) { return best }
        return palette.max { RGBA.contrast($0.colour.over(background), background) < RGBA.contrast($1.colour.over(background), background) }
    }
}

nonisolated struct Theme: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var tagline: String
    /// True for light controls on a dark page.
    let isDark: Bool

    var page: RGBA          // tab background
    var panel: RGBA         // cards and sections
    var panelEdge: RGBA     // hairline around panels
    var track: RGBA         // inactive arcs, grooves, off segments
    var accent: RGBA        // the value / "on" colour
    var text: RGBA          // primary text
    var textMuted: RGBA     // parameter names
    var capTop: RGBA        // knob cap and fader thumb gradient
    var capBottom: RGBA
    var capEdge: RGBA
    var pointer: RGBA       // pointer line on a cap
    var shadow: RGBA
    /// Multiplier on the width of every outline the renderer strokes (1 = as designed).
    var outline: Double = 1

    func withAccent(_ colour: RGBA) -> Theme {
        var copy = self
        copy.accent = colour
        return copy
    }

    /// Text on the page must reach 4.5:1 (docs/ui-design.md).
    var mutedTextContrast: Double { RGBA.contrast(textMuted, page) }
    var textContrast: Double { RGBA.contrast(text, page) }

    // MARK: Launch themes

    /// Dark controls and type on a warm paper page.
    static let inkOnPaper = Theme(
        id: "ink-on-paper", name: "Ink on Paper", tagline: "Dark controls on a light page", isDark: false,
        page: RGBA(0xF1EEE7), panel: RGBA(0xFAF8F3), panelEdge: RGBA(0xD5CFC2), track: RGBA(0xD2CCBE),
        accent: RGBA(0xE2552B), text: RGBA(0x1B1B1F), textMuted: RGBA(0x625E55),
        capTop: RGBA(0x44444B), capBottom: RGBA(0x18181C), capEdge: RGBA(0x0C0C0E),
        pointer: RGBA(0xF1EEE7), shadow: RGBA(0x000000, alpha: 0.28))

    /// Light controls and type on a deep blue-black page.
    static let glowOnNight = Theme(
        id: "glow-on-night", name: "Glow on Night", tagline: "Light controls on a dark page", isDark: true,
        page: RGBA(0x111216), panel: RGBA(0x1A1C21), panelEdge: RGBA(0x2D3038), track: RGBA(0x353942),
        accent: RGBA(0x4FE3C1), text: RGBA(0xF3F4F6), textMuted: RGBA(0xA4A9B4),
        capTop: RGBA(0xF4F5F8), capBottom: RGBA(0xB9BDC8), capEdge: RGBA(0xE9EBF0),
        pointer: RGBA(0x111216), shadow: RGBA(0x000000, alpha: 0.55))

    static let all: [Theme] = [.inkOnPaper, .glowOnNight]

    /// Flat: plain panels, dark caps with a white pointer and a thick accent arc, no glow. After the SDK's desktop
    /// window look (gui_builder.py). One page colour each; the controls follow it.
    static let flat: [Theme] = [
        flatTheme("navy", "Flat Navy", "Cool navy, cyan accent", page: 0x101820, panel: 0x192A35, edge: 0x315063,
                  track: 0x33444F, accent: 0x39D5FF, text: 0xFFFFFF, muted: 0xB4C6CF, cap: 0x1E2328),
        flatTheme("graphite", "Flat Graphite", "Neutral graphite, amber accent", page: 0x141517, panel: 0x202226, edge: 0x34373D,
                  track: 0x3A3D44, accent: 0xFFA21A, text: 0xF4F4F5, muted: 0xB8BBC2, cap: 0x1C1D20),
        flatTheme("ember", "Flat Ember", "Warm dark brown, orange accent", page: 0x1A1311, panel: 0x27201C, edge: 0x47362F,
                  track: 0x43352E, accent: 0xFF6A3D, text: 0xFFF6F0, muted: 0xD2BDB2, cap: 0x211A17),
        flatTheme("moss", "Flat Moss", "Deep green, mint accent", page: 0x0F1714, panel: 0x18241F, edge: 0x2E4339,
                  track: 0x30423A, accent: 0x7EE08A, text: 0xF2FAF4, muted: 0xB3C8BC, cap: 0x1A221E),
        flatTheme("plum", "Flat Plum", "Dark violet, lilac accent", page: 0x151221, panel: 0x211B31, edge: 0x3B3155,
                  track: 0x393050, accent: 0xC38BFF, text: 0xF7F3FF, muted: 0xC2B8D8, cap: 0x1D1829),
        flatTheme("paper", "Flat Paper", "Light grey page, dark knobs, blue accent", page: 0xEEF0F3, panel: 0xFFFFFF, edge: 0xCDD3DA,
                  track: 0xD3D8DF, accent: 0x1F7FE0, text: 0x15191E, muted: 0x555E69, cap: 0x2A2F35, isDark: false)
    ]

    private static func flatTheme(_ id: String, _ name: String, _ tagline: String, page: UInt32, panel: UInt32, edge: UInt32,
                                  track: UInt32, accent: UInt32, text: UInt32, muted: UInt32, cap: UInt32,
                                  isDark: Bool = true) -> Theme {
        let capColour = RGBA(cap)
        return Theme(id: "flat-\(id)", name: name, tagline: tagline, isDark: isDark,
                     page: RGBA(page), panel: RGBA(panel), panelEdge: RGBA(edge), track: RGBA(track),
                     accent: RGBA(accent), text: RGBA(text), textMuted: RGBA(muted),
                     capTop: capColour.mixed(with: RGBA(0xFFFFFF), 0.07), capBottom: capColour,
                     capEdge: capColour.mixed(with: RGBA(0x000000), 0.4),
                     pointer: RGBA(0xFFFFFF), shadow: RGBA(0x000000, alpha: isDark ? 0.45 : 0.25))
    }

    /// True for the flat family, whose knobs look best in the Flat style.
    var isFlat: Bool { id.hasPrefix("flat-") }

    /// Every theme built into the app, for finding one by id.
    static var builtIn: [Theme] { all + flat + sdkKits }

    /// The SDK's official UI kits (tools/make_ui_kit.py): the same dark greys, one accent each.
    static let sdkKits: [Theme] = [
        ("mpc-red", "MPC Red", 0xD31145), ("amber", "Amber", 0xFFA21A), ("cyan", "Cyan", 0x19C6E0),
        ("lime", "Lime", 0x8FD21F), ("violet", "Violet", 0x9B63FF), ("mono", "Mono", 0xE4E4E6)
    ].map { id, name, accent in
        Theme(id: "sdk-\(id)", name: "SDK \(name)", tagline: "The SDK's official \(id) kit", isDark: true,
              page: RGBA(0x1E1D1E), panel: RGBA(0x2A2A2D), panelEdge: RGBA(0x3C3C40), track: RGBA(0x434347),
              accent: RGBA(UInt32(accent)), text: RGBA(0xF2F2F2), textMuted: RGBA(0xB9B9BD),
              capTop: RGBA(0x3C3C40), capBottom: RGBA(0x171718), capEdge: RGBA(0x0E0E0F),
              pointer: RGBA(0xF2F2F2), shadow: RGBA(0x000000, alpha: 0.5))
    }

    /// Accent swatches that work on both themes.
    static let accentChoices: [(name: String, colour: RGBA)] = [
        ("Vermilion", RGBA(0xE2552B)), ("Mint", RGBA(0x4FE3C1)), ("Amber", RGBA(0xFFB020)),
        ("Cyan", RGBA(0x2EC4F1)), ("Magenta", RGBA(0xE0457B)), ("Lime", RGBA(0xA6E22E)),
        ("Violet", RGBA(0x8A6BFF)), ("MPC Red", RGBA(0xD31145))
    ]
}

nonisolated extension RGBA {
    /// Hue, saturation and brightness, each 0...1.
    var hsb: (h: Double, s: Double, b: Double) {
        let top = max(r, g, b), low = min(r, g, b), delta = top - low
        var h = 0.0
        if delta > 0 {
            if top == r { h = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if top == g { h = (b - r) / delta + 2 }
            else { h = (r - g) / delta + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, top == 0 ? 0 : delta / top, top)
    }

    init(h: Double, s: Double, b: Double) {
        let c = b * s
        let x = c * (1 - abs((h * 6).truncatingRemainder(dividingBy: 2) - 1))
        let m = b - c
        let (r, g, bl): (Double, Double, Double)
        switch Int(h * 6) % 6 {
        case 0: (r, g, bl) = (c, x, 0)
        case 1: (r, g, bl) = (x, c, 0)
        case 2: (r, g, bl) = (0, c, x)
        case 3: (r, g, bl) = (0, x, c)
        case 4: (r, g, bl) = (x, 0, c)
        default: (r, g, bl) = (c, 0, x)
        }
        self.init(r: r + m, g: g + m, b: bl + m)
    }

    /// "rrggbb"
    var hex: String { String(argbString.suffix(6)) }
}
