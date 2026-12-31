//
//  ComponentScaling.swift
//  MPC UI Studio
//
//  Scales a generated or saved component, artwork included.  Resizing only the
//  bounds of a widget would leave its pictures at their old size, so film
//  strips (frame by frame) and plain images are resampled and written under a
//  new name; the original files, which other widgets may share, are untouched.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum ComponentScaling {

    /// Largest enlargement applied automatically; more than that would just be blurry.
    static let maxFactor: CGFloat = 2

    /// Components that use shared definitions keep their size: their artwork lives inside the
    /// definitions, which are shared with other widgets.
    static func canScale(_ component: GeneratedComponent) -> Bool {
        component.definitions.isEmpty && component.bounds.width > 0 && component.bounds.height > 0
    }

    /// The component scaled uniformly to the largest size that fits inside `target`, centred on it.
    /// With a `container` (such as the Q-Link row it sits in) it also never grows past the container
    /// minus `padding`, and is shifted back inside if it would poke out. Within 1 % of the current
    /// size the artwork is left alone and the component is only moved.
    static func fitted(_ component: GeneratedComponent, into target: CGRect,
                       within container: CGRect? = nil, padding: CGFloat = 8) -> GeneratedComponent {
        guard canScale(component), target.width > 0, target.height > 0 else { return component }
        let old = component.bounds
        var factor = min(target.width / old.width, target.height / old.height, maxFactor)
        let room = container?.insetBy(dx: padding, dy: padding)
        if let room, room.width > 0, room.height > 0 {
            factor = min(factor, room.width / old.width, room.height / old.height)
        }
        if abs(factor - 1) <= 0.01 { factor = 1 }

        var centre = CGPoint(x: target.midX, y: target.midY)
        if let room, room.width > 0, room.height > 0 {
            let half = CGSize(width: old.width * factor / 2, height: old.height * factor / 2)
            centre.x = min(max(centre.x, room.minX + half.width), room.maxX - half.width)
            centre.y = min(max(centre.y, room.minY + half.height), room.maxY - half.height)
        }
        return scaled(component, by: factor, centredOn: centre, resampleArtwork: factor != 1)
    }

    static func scaled(_ component: GeneratedComponent, by factor: CGFloat, centredOn centre: CGPoint,
                       resampleArtwork: Bool = true) -> GeneratedComponent {
        var result = component
        let old = component.bounds
        let size = CGSize(width: old.width * factor, height: old.height * factor)
        let origin = CGPoint(x: centre.x - size.width / 2, y: centre.y - size.height / 2)
        result.bounds = CGRect(origin: origin, size: size)

        // Artwork first, so the entries can be pointed at the new files in one pass.
        var renames: [String: String] = [:]
        if resampleArtwork {
            let frames = filmStripFrames(in: component.entries)
            let percent = Int((factor * 100).rounded())
            for (path, data) in component.assets {
                guard ComponentCapture.imagePaths(in: .array(component.entries)).contains(path),
                      let scaled = resample(data, by: factor, frames: frames[path] ?? 1) else { continue }
                let newPath = path.replacingOccurrences(of: ".png", with: "@\(percent).png", options: [.caseInsensitive, .backwards])
                renames[path] = newPath
                result.assets.removeValue(forKey: path)
                result.assets[newPath] = scaled
            }
        }

        result.entries = component.entries.map { entry in
            var entry = ComponentCapture.rewrite(entry, using: renames)
            if let rect = ComponentCapture.boundsRect(of: entry) {
                let moved = CGRect(x: origin.x + (rect.minX - old.minX) * factor,
                                   y: origin.y + (rect.minY - old.minY) * factor,
                                   width: rect.width * factor, height: rect.height * factor)
                ComponentCapture.setBounds(moved, on: &entry)
            }
            return entry
        }
        return result
    }

    // MARK: Groups

    /// How a group of widgets is scaled together: every rectangle moves with the group's centre
    /// and grows by `factor`. Inside a `container` (a Q-Link row) the factor is capped so the whole
    /// group still fits with `padding`, and the group is shifted back in if it would poke out.
    struct GroupPlan: Equatable {
        var factor: CGFloat
        /// The group's bounds after scaling.
        var union: CGRect
        /// Add this to every scaled centre.
        var shift: CGSize
    }

    static func groupPlan(union: CGRect, requested: CGFloat, container: CGRect? = nil, padding: CGFloat = 8) -> GroupPlan {
        var factor = min(max(requested, 0.1), maxFactor)
        let room = container?.insetBy(dx: padding, dy: padding)
        if let room, room.width > 0, room.height > 0, union.width > 0, union.height > 0 {
            factor = min(factor, room.width / union.width, room.height / union.height)
        }
        if abs(factor - 1) <= 0.01 { factor = 1 }
        var scaled = CGRect(x: union.midX - union.width * factor / 2, y: union.midY - union.height * factor / 2,
                            width: union.width * factor, height: union.height * factor)
        var shift = CGSize.zero
        if let room, room.width > 0, room.height > 0 {
            // Pull in from whichever side pokes out (the left edge wins when both do).
            shift.width = scaled.minX < room.minX ? room.minX - scaled.minX : (scaled.maxX > room.maxX ? room.maxX - scaled.maxX : 0)
            shift.height = scaled.minY < room.minY ? room.minY - scaled.minY : (scaled.maxY > room.maxY ? room.maxY - scaled.maxY : 0)
            scaled = scaled.offsetBy(dx: shift.width, dy: shift.height)
        }
        return GroupPlan(factor: factor, union: scaled, shift: shift)
    }

    /// Where a rectangle of the group ends up under `plan`.
    static func transform(_ rect: CGRect, in union: CGRect, plan: GroupPlan) -> CGRect {
        let centre = CGPoint(x: union.midX + (rect.midX - union.midX) * plan.factor + plan.shift.width,
                             y: union.midY + (rect.midY - union.midY) * plan.factor + plan.shift.height)
        let size = CGSize(width: rect.width * plan.factor, height: rect.height * plan.factor)
        return CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Artwork

    /// Film-strip path → number of frames, for every Knob-style entry.
    private static func filmStripFrames(in entries: [JSON]) -> [String: Int] {
        var found: [String: Int] = [:]
        func walk(_ value: JSON) {
            switch value {
            case .array(let items): items.forEach(walk)
            case .object(let object):
                if let path = object["filmStrip"]?.stringValue, !path.isEmpty,
                   let frames = object["numFrames"]?.intValue, frames > 1 { found[path] = frames }
                object.members.forEach { walk($0.value) }
            default: break
            }
        }
        entries.forEach(walk)
        return found
    }

    /// Resamples PNG data by `factor`. A film strip (frames stacked vertically) is scaled frame by
    /// frame so every frame keeps whole-pixel edges and the strip height stays a multiple of the count. A strip whose
    /// height does not divide by the count (the linter warns about it) is cut into equal frames and the few spare rows
    /// at the bottom are dropped, instead of leaving the picture unscaled.
    static func resample(_ png: Data, by factor: CGFloat, frames: Int) -> Data? {
        guard let image = CGImage.decoded(png), frames >= 1, image.height >= frames else { return nil }
        let frameWidth = image.width, frameHeight = image.height / frames
        let newWidth = max(1, Int((CGFloat(frameWidth) * factor).rounded()))
        let newFrameHeight = max(1, Int((CGFloat(frameHeight) * factor).rounded()))

        guard let context = CGContext(
            data: nil, width: newWidth, height: newFrameHeight * frames, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        for frame in 0..<frames {
            // Each frame is cut out and drawn on its own so neighbouring frames never bleed together.
            guard let piece = image.cropping(to: CGRect(x: 0, y: frame * frameHeight, width: frameWidth, height: frameHeight)) else { return nil }
            // CGContext's origin is bottom-left; frame 0 is the top of the strip.
            let y = (frames - 1 - frame) * newFrameHeight
            context.draw(piece, in: CGRect(x: 0, y: y, width: newWidth, height: newFrameHeight))
        }
        guard let scaled = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, scaled, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
