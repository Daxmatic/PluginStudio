#!/usr/bin/env swift
// Generates the macOS app icon set and the welcome artwork for Plugin Studio.
// Usage: swift scripts/make_icons.swift   (run from the repo root)
import AppKit
import CoreGraphics

let root = FileManager.default.currentDirectoryPath
let iconDir = "\(root)/MPC UI Studio/Assets.xcassets/AppIcon.appiconset"
let welcomeDir = "\(root)/MPC UI Studio/Assets.xcassets/WelcomeArt.imageset"

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
}

/// Draws the icon artwork into a square of `s` points. `padded` adds the macOS icon margin.
func drawIcon(_ c: CGContext, size s: CGFloat, padded: Bool) {
    let inset = padded ? s * 0.098 : 0
    let body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = body.width * 0.225
    let squircle = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    c.saveGState()
    c.addPath(squircle); c.clip()
    // Night background with a soft glow.
    let space = CGColorSpaceCreateDeviceRGB()
    let bg = CGGradient(colorsSpace: space, colors: [rgb(0.17, 0.16, 0.22), rgb(0.05, 0.05, 0.08)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(bg, start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.minY), options: [])
    let glow = CGGradient(colorsSpace: space, colors: [rgb(0.95, 0.15, 0.30, 0.35), rgb(0.95, 0.15, 0.30, 0)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(glow, startCenter: CGPoint(x: body.midX, y: body.midY + body.height * 0.05), startRadius: 0,
                         endCenter: CGPoint(x: body.midX, y: body.midY + body.height * 0.05), endRadius: body.width * 0.55, options: [])

    // Knob: track arc, value arc, pointer.
    let centre = CGPoint(x: body.midX, y: body.midY + body.height * 0.03)
    let r = body.width * 0.27
    let line = body.width * 0.075
    func arc(_ from: CGFloat, _ to: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.addArc(center: centre, radius: r, startAngle: from, endAngle: to, clockwise: true)
        return p
    }
    let start = CGFloat(225) * .pi / 180          // lower left
    let end = CGFloat(-45) * .pi / 180            // lower right
    let value = start - (start - end) * 0.68
    c.setLineCap(.round); c.setLineWidth(line)
    c.addPath(arc(start, end)); c.setStrokeColor(rgb(1, 1, 1, 0.16)); c.strokePath()
    c.addPath(arc(start, value)); c.setStrokeColor(rgb(0.96, 0.18, 0.33)); c.strokePath()
    // Knob cap
    let cap = CGRect(x: centre.x - r * 0.68, y: centre.y - r * 0.68, width: r * 1.36, height: r * 1.36)
    let capGrad = CGGradient(colorsSpace: space, colors: [rgb(0.30, 0.30, 0.37), rgb(0.14, 0.14, 0.19)] as CFArray, locations: [0, 1])!
    c.saveGState(); c.addEllipse(in: cap); c.clip()
    c.drawLinearGradient(capGrad, start: CGPoint(x: cap.midX, y: cap.maxY), end: CGPoint(x: cap.midX, y: cap.minY), options: [])
    c.restoreGState()
    c.setLineWidth(line * 0.22); c.setStrokeColor(rgb(1, 1, 1, 0.18)); c.strokeEllipse(in: cap)
    // Pointer
    c.setLineWidth(line * 0.6); c.setStrokeColor(rgb(1, 1, 1))
    c.move(to: CGPoint(x: centre.x + cos(value) * r * 0.22, y: centre.y + sin(value) * r * 0.22))
    c.addLine(to: CGPoint(x: centre.x + cos(value) * r * 0.58, y: centre.y + sin(value) * r * 0.58))
    c.strokePath()

    // Fader strip along the bottom: track and thumb.
    let trackY = body.minY + body.height * 0.15
    let trackX0 = body.minX + body.width * 0.2, trackX1 = body.maxX - body.width * 0.2
    c.setLineWidth(line * 0.55); c.setStrokeColor(rgb(1, 1, 1, 0.16))
    c.move(to: CGPoint(x: trackX0, y: trackY)); c.addLine(to: CGPoint(x: trackX1, y: trackY)); c.strokePath()
    let thumbX = trackX0 + (trackX1 - trackX0) * 0.62
    c.setStrokeColor(rgb(0.96, 0.18, 0.33))
    c.move(to: CGPoint(x: trackX0, y: trackY)); c.addLine(to: CGPoint(x: thumbX, y: trackY)); c.strokePath()
    let thumb = CGRect(x: thumbX - body.width * 0.045, y: trackY - body.width * 0.05, width: body.width * 0.09, height: body.width * 0.1)
    c.setFillColor(rgb(1, 1, 1)); c.addPath(CGPath(roundedRect: thumb, cornerWidth: thumb.width * 0.3, cornerHeight: thumb.width * 0.3, transform: nil)); c.fillPath()
    c.restoreGState()

    // Edge highlight
    c.addPath(squircle); c.setLineWidth(max(1, s * 0.004)); c.setStrokeColor(rgb(1, 1, 1, 0.12)); c.strokePath()
}

func png(pixels: Int, draw: (CGContext, CGFloat) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.interpolationQuality = .high
    draw(cg, CGFloat(pixels))
    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(atPath: iconDir, withIntermediateDirectories: true)
let sizes: [(Int, Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
var images: [String] = []
for (points, scale) in sizes {
    let px = points * scale
    let name = "icon_\(points)x\(points)@\(scale)x.png"
    try png(pixels: px) { c, s in drawIcon(c, size: s, padded: true) }.write(to: URL(fileURLWithPath: "\(iconDir)/\(name)"))
    images.append("""
        {"filename" : "\(name)", "idiom" : "mac", "scale" : "\(scale)x", "size" : "\(points)x\(points)"}
    """)
}
let contents = """
{
  "images" : [
\(images.joined(separator: ",\n"))
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
"""
try contents.write(toFile: "\(iconDir)/Contents.json", atomically: true, encoding: .utf8)

// Artwork for the in-app welcome screen (the Mac has no launch images).
try FileManager.default.createDirectory(atPath: welcomeDir, withIntermediateDirectories: true)
try png(pixels: 512) { c, s in drawIcon(c, size: s, padded: false) }.write(to: URL(fileURLWithPath: "\(welcomeDir)/welcome.png"))
try """
{
  "images" : [ { "filename" : "welcome.png", "idiom" : "universal" } ],
  "info" : { "author" : "xcode", "version" : 1 }
}
""".write(toFile: "\(welcomeDir)/Contents.json", atomically: true, encoding: .utf8)
print("Wrote \(sizes.count) icons and the welcome artwork.")
