//
//  LabelBackdrop.swift
//  MPC UI Studio
//
//  The colour a label's text is actually read against. Text usually sits on a card, a panel or a switch
//  segment, not on the bare page, so judging contrast against the page colour gets it backwards when a
//  light card sits on a dark page: the check (and its fix) would ask for light text on the light card.
//  This paints what lies under the label, in paint order, and averages it over the label's box:
//  the page colour, then every Image widget (fill colour and picture) and every Button's resting
//  picture that was painted before the label and overlaps it.
//

import CoreGraphics
import Foundation
import ImageIO

nonisolated enum LabelBackdrop {

    /// Pictures are drawn into a small bitmap; the average needs no more detail than this.
    private static let sampleSide = 48

    /// The average colour under `label`. `page` is the tab's background; `image` loads a skin picture by its path.
    static func colour(behind label: SceneNode, in nodes: [SceneNode], page: RGBA, image: (String) -> CGImage?) -> RGBA {
        let box = label.rect
        guard box.width >= 1, box.height >= 1, let at = nodes.firstIndex(where: { $0.id == label.id }) else { return page }
        let layers = nodes[..<at].filter { !$0.isContainer && $0.rect.intersects(box) && ($0.type == "Image" || $0.type == "Button") }
        guard !layers.isEmpty else { return page }

        let scale = CGFloat(sampleSide) / max(box.width, box.height)
        let w = max(1, Int((box.width * scale).rounded())), h = max(1, Int((box.height * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return page }
        let painted = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.setFillColor(RGBA(r: page.r, g: page.g, b: page.b).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            // Skin coordinates run downwards from the top; the bitmap's run upwards from the bottom.
            func place(_ r: CGRect) -> CGRect {
                CGRect(x: (r.minX - box.minX) * scale, y: CGFloat(h) - (r.maxY - box.minY) * scale,
                       width: r.width * scale, height: r.height * scale)
            }
            for node in layers { paint(node, into: ctx, at: place, image: image) }
            return true
        }
        guard painted else { return page }

        var r = 0.0, g = 0.0, b = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            r += Double(pixels[i]); g += Double(pixels[i + 1]); b += Double(pixels[i + 2])
        }
        let count = Double(w * h) * 255
        return RGBA(r: r / count, g: g / count, b: b / count)
    }

    /// One layer as the canvas draws it: an Image's fill colour and picture (stretched, the first frame of a
    /// film strip), or a Button's resting picture at its own size, centred.
    private static func paint(_ node: SceneNode, into ctx: CGContext, at place: (CGRect) -> CGRect, image: (String) -> CGImage?) {
        let data = node.data
        if node.type == "Image" {
            if let fill = RGBA.fromARGB(data["colour"]?.stringValue), fill.a > 0 {
                ctx.setFillColor(fill.cgColor)
                ctx.fill(place(node.rect))
            }
            guard let name = data["image"]?.stringValue, !name.isEmpty, var picture = image(name) else { return }
            if data["imageType"]?.stringValue == "FilmStrip", let frames = data["numFrames"]?.intValue, frames > 1,
               let first = picture.cropping(to: CGRect(x: 0, y: 0, width: picture.width, height: picture.height / frames)) {
                picture = first
            }
            ctx.draw(picture, in: place(node.rect))
        } else {
            let group = data["numButtonsInGroup"]?.intValue ?? 1
            let lit = group > 1 && data["buttonId"]?.intValue == 0
            guard let name = (lit ? data["onImage"] : data["offImage"])?.stringValue, !name.isEmpty,
                  let picture = image(name) else { return }
            let size = CGSize(width: picture.width, height: picture.height)
            let r = node.rect
            ctx.draw(picture, in: place(CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2,
                                               width: size.width, height: size.height)))
        }
    }

    /// Loads pictures from a skin folder once per use (for the checks, which run away from the main actor).
    final class Loader {
        private let folder: URL
        private var cache: [String: CGImage?] = [:]

        init(folder: URL) { self.folder = folder }

        func image(_ path: String) -> CGImage? {
            if let hit = cache[path] { return hit }
            let url = folder.appending(path: path)
            let loaded = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            cache[path] = loaded
            return loaded
        }
    }
}
