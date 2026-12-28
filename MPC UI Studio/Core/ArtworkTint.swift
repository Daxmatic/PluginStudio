//
//  ArtworkTint.swift
//  MPC UI Studio
//
//  Re-colours existing artwork (PNG) into a style's palette, keeping every pixel's shape, shading
//  and transparency. Used for pictures a style cannot regenerate, such as the SDK's MPE page
//  (panel, switches, fields). Dark neutral pixels become the style's page colour, light neutral
//  pixels (icons, chevrons) its heading colour, and saturated pixels (the "on" accent) its heading
//  colour too, shaded like the original.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum ArtworkTint {

    struct Palette: Sendable {
        var background: RGBA
        var accent: RGBA

        init(background hex: String, accent accentHex: String) {
            func rgba(_ hex: String) -> RGBA { RGBA(UInt32(hex.suffix(6), radix: 16) ?? 0x808080) }
            background = rgba(hex)
            accent = rgba(accentHex)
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

    /// One pixel: neutral greys take the page colour (shaded by lightness); light greys and saturated
    /// accents take the accent colour.
    static func recolour(r: Double, g: Double, b: Double, palette: Palette) -> (r: Double, g: Double, b: Double) {
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let saturation = max(r, g, b) - min(r, g, b)
        let bg = palette.background, ac = palette.accent
        func mix(_ x: RGBA, _ y: RGBA, _ t: Double) -> (r: Double, g: Double, b: Double) {
            let t = max(0, min(1, t))
            return (x.r + (y.r - x.r) * t, x.g + (y.g - x.g) * t, x.b + (y.b - x.b) * t)
        }
        if saturation > 0.2 {
            // Accent: keep the original's shading (its lightness against the SDK red's), clamped.
            let shade = max(0.45, min(1.15, lum / 0.30))
            return (min(1, ac.r * shade), min(1, ac.g * shade), min(1, ac.b * shade))
        }
        let dark = RGBA(r: bg.r * 0.6, g: bg.g * 0.6, b: bg.b * 0.6)
        if lum <= 0.35 {
            // Fills, borders and shadows: from darker than the page to a lifted page colour.
            let lifted = RGBA(r: bg.r + (ac.r - bg.r) * 0.18, g: bg.g + (ac.g - bg.g) * 0.18, b: bg.b + (ac.b - bg.b) * 0.18)
            return mix(dark, lifted, lum / 0.35)
        }
        // Icons and chevrons: from the lifted colour up to the accent.
        let lifted = RGBA(r: bg.r + (ac.r - bg.r) * 0.18, g: bg.g + (ac.g - bg.g) * 0.18, b: bg.b + (ac.b - bg.b) * 0.18)
        return mix(lifted, ac, (lum - 0.35) / 0.65)
    }
}
