//
//  ArtworkTint.swift
//  MPC UI Studio
//
//  Re-colours existing artwork (PNG) into a style's palette, keeping every pixel's shape, shading
//  and transparency. Used for pictures a style cannot regenerate, such as the SDK's MPE page
//  (panel, switches, fields). Dark neutral pixels (fills, borders) become the style's card colour,
//  light neutral pixels (icons, chevrons) its heading colour, and saturated pixels (the "on" accent)
//  its focus colour, shaded like the original.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum ArtworkTint {

    struct Palette: Sendable {
        /// Fills and borders.
        var fill: RGBA
        /// The "on" state: what the SDK draws in its red.
        var accent: RGBA
        /// Icons, chevrons and other light marks.
        var ink: RGBA

        init(fill: String, accent: String, ink: String) {
            self.init(fill: Self.rgba(fill), accent: Self.rgba(accent), ink: Self.rgba(ink))
        }

        init(fill: RGBA, accent: RGBA, ink: RGBA) {
            self.fill = fill
            self.accent = accent
            self.ink = ink
        }

        private static func rgba(_ hex: String) -> RGBA { RGBA(UInt32(hex.suffix(6), radix: 16) ?? 0x808080) }

        /// A palette whose marks stay readable: the first ink that stands out on the fill (else black or
        /// white), the first accent that shows on the fill, shaded away from the ink when the two are too
        /// close (a white lock icon on a white "on" state would vanish).
        static func readable(fill fillHex: String, accents: [String?], inks: [String?]) -> Palette {
            let fill = rgba(fillHex)
            let white = RGBA(0xFFFFFF), black = RGBA(0x000000)
            let fallbackInk = RGBA.contrast(white, fill) >= RGBA.contrast(black, fill) ? white : black
            let ink = inks.compactMap { $0.map(rgba) }.first { RGBA.contrast($0, fill) >= 3 } ?? fallbackInk
            let candidates = accents.compactMap { $0.map(rgba) }
            var accent = candidates.first { RGBA.contrast($0, fill) >= 1.6 } ?? candidates.first ?? ink
            let away = ink.luminance > 0.5 ? black : white
            var t = 0.0
            while RGBA.contrast(accent, ink) < 2.2, t < 0.8 {
                t += 0.1
                accent = accent.mixed(with: away, 0.1 / (1.1 - t))
            }
            return Palette(fill: fill, accent: accent, ink: ink)
        }
    }

    /// The tinted PNG, or nil if `data` is not an image.
    static func tinted(_ data: Data, palette: Palette) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return nil }

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255
            guard a > 0 else { continue }
            // Un-premultiply to work on the true colour.
            let r = min(1, Double(pixels[i]) / 255 / a), g = min(1, Double(pixels[i + 1]) / 255 / a), b = min(1, Double(pixels[i + 2]) / 255 / a)
            let out = recolour(r: r, g: g, b: b, palette: palette)
            pixels[i] = UInt8((out.r * a * 255).rounded())
            pixels[i + 1] = UInt8((out.g * a * 255).rounded())
            pixels[i + 2] = UInt8((out.b * a * 255).rounded())
        }

        let result: CGImage? = pixels.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        guard let result else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, result, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// One pixel: dark neutral greys take the fill colour (shaded by lightness), light greys the ink colour,
    /// and saturated pixels the accent.
    static func recolour(r: Double, g: Double, b: Double, palette: Palette) -> (r: Double, g: Double, b: Double) {
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let saturation = max(r, g, b) - min(r, g, b)
        let fill = palette.fill, ac = palette.accent, ink = palette.ink
        func mix(_ x: RGBA, _ y: RGBA, _ t: Double) -> (r: Double, g: Double, b: Double) {
            let t = max(0, min(1, t))
            return (x.r + (y.r - x.r) * t, x.g + (y.g - x.g) * t, x.b + (y.b - x.b) * t)
        }
        if saturation > 0.2 {
            // Accent: keep the original's shading (its lightness against the SDK red's), clamped.
            let shade = max(0.45, min(1.15, lum / 0.30))
            return (min(1, ac.r * shade), min(1, ac.g * shade), min(1, ac.b * shade))
        }
        let dark = RGBA(r: fill.r * 0.6, g: fill.g * 0.6, b: fill.b * 0.6)
        let lifted = fill.mixed(with: ink, 0.18)
        if lum <= 0.35 {
            // Fills, borders and shadows: from darker than the card to a lifted card colour.
            return mix(dark, lifted, lum / 0.35)
        }
        // Icons and chevrons: from the lifted colour up to the ink.
        return mix(lifted, ink, (lum - 0.35) / 0.65)
    }
}
