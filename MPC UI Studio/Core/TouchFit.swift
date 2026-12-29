//
//  TouchFit.swift
//  MPC UI Studio
//
//  Brings touch controls and their pictures to the SDK's rules where the per-page fixes can't reach:
//  inside shared component definitions (a radio switch, a combobox field), which every use of the
//  component shares. It answers the validator's two layout warnings:
//
//    - "controls smaller than 48 x 48 px": the segments of a switch are laid out again, evenly across
//      the component, the way the SDK's own kit does it (15 px margins, 8 px gaps, 56 px tall under
//      the name); other small controls in a definition are enlarged inside the component.
//    - "picture drawn at its own size in bounds of another size": the picture is redrawn at exactly
//      its entry's size and saved under a new name; the original file, which others may use, stays.
//
//  Pictures inside a definition are shared by every use, so they never carry one control's caption:
//  they are redrawn nine-slice (corners and edges kept, the middle stretched). A page-level button
//  picture may have its caption drawn in, so one that is too large is only shrunk evenly.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum TouchFit {

    static let minTouch: CGFloat = 48
    /// The SDK kit's segment layout in a 278 x 107 slot (gen_ui.py SEGMENTS, SEGMENT_Y/H).
    static let segmentHeight: CGFloat = 56
    static let segmentMargin: CGFloat = 15
    static let segmentGap: CGFloat = 8
    static let bottomMargin: CGFloat = 7

    struct Report: Equatable {
        /// Switches whose segments were laid out again.
        var switches = 0
        /// Other touch controls enlarged to 48 px.
        var grown = 0
        /// Pictures redrawn at their entry's size.
        var pictures = 0
        var total: Int { switches + grown + pictures }
    }

    // MARK: Layout rules

    /// `count` segments spread evenly across a component of `size`, below `top` (the bottom of the name
    /// label). Nil when they can't each be 48 px wide. In a 278 x 107 slot this is exactly the SDK kit's
    /// layout: x 15/143 (2), 15/100/185 (3), 15/79/143/207 (4); y 44, 56 tall.
    static func segmentRects(count: Int, in size: CGSize, below top: CGFloat) -> [CGRect]? {
        guard count > 1 else { return nil }
        let n = CGFloat(count)
        var margin = segmentMargin, gap = segmentGap
        var width = ((size.width - 2 * margin - (n - 1) * gap) / n).rounded(.down)
        if width < minTouch {        // a narrow component: tighter spacing before giving up
            margin = 4; gap = 4
            width = ((size.width - 2 * margin - (n - 1) * gap) / n).rounded(.down)
        }
        guard width >= minTouch else { return nil }

        let bottom = size.height - (size.height >= 80 ? bottomMargin : 0)
        var height = min(segmentHeight, bottom - top)
        if height < minTouch { height = min(minTouch, size.height) }
        let y = max(0, bottom - height)
        return (0..<count).map { i in
            CGRect(x: margin + CGFloat(i) * (width + gap), y: y, width: width, height: height)
        }
    }

    // MARK: Whole file

    /// Fix every local definition and every page of a touch TUI.json in place.
    /// - Parameters:
    ///   - instanceSizes: the size each definition is placed at (the smallest when it is used at several sizes).
    ///   - picture: the PNG data of a skin-relative image path.
    /// - Returns: what changed, and the new pictures (skin-relative path → PNG) to write into the skin folder.
    static func apply(to root: inout JSON, instanceSizes: [String: CGSize],
                      picture: @escaping (String) -> Data?) -> (report: Report, assets: [String: Data]) {
        var report = Report()
        var pictures = PictureFitter(load: picture)

        let base: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")]
        for (i, definition) in (root.value(at: base)?.arrayValue ?? []).enumerated() {
            guard let key = definition["key"]?.stringValue else { continue }
            let listPath = base + [.index(i), .key("value"), .key("componentsData")]
            guard var list = root.value(at: listPath)?.arrayValue, !list.isEmpty else { continue }
            let size = instanceSizes[key] ?? extent(of: list)
            guard size.width > 0, size.height > 0 else { continue }
            let changed = fixDefinition(&list, size: size, report: &report)
            pictures.fit(&list, shared: true, resized: changed, report: &report)
            root.setValue(.array(list), at: listPath)
        }

        for (i, tab) in (root["pageData"]?["tabs"]?.arrayValue ?? []).enumerated() where tab["componentDefinition"] != nil {
            let listPath: JSONPath = [.key("pageData"), .key("tabs"), .index(i), .key("componentDefinition"), .key("componentsData")]
            guard var list = root.value(at: listPath)?.arrayValue, !list.isEmpty else { continue }
            pictures.fit(&list, shared: false, resized: [], report: &report)
            root.setValue(.array(list), at: listPath)
        }
        return (report, pictures.made)
    }

    // MARK: Resizing a definition

    /// Shrink (or grow) the local definition `key` from `old` to `new`, as every use of it is placed: positions and
    /// sizes follow the new box, knobs keep their size and only move (their film strips are drawn at a fixed size),
    /// and pictures are redrawn to their entries' new sizes. Returns the new pictures to write, or nil when the
    /// definition isn't there.
    static func resizeDefinition(_ key: String, in root: inout JSON, from old: CGSize, to new: CGSize,
                                 picture: @escaping (String) -> Data?) -> [String: Data]? {
        let base: JSONPath = [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")]
        guard old.width > 0, old.height > 0, new.width > 0, new.height > 0,
              let index = root.value(at: base)?.arrayValue?.firstIndex(where: { $0["key"]?.stringValue == key }) else { return nil }
        let listPath = base + [.index(index), .key("value"), .key("componentsData")]
        guard var list = root.value(at: listPath)?.arrayValue else { return nil }
        let sx = new.width / old.width, sy = new.height / old.height
        var changed = Set<Int>()
        for i in list.indices {
            guard let r = rect(of: list[i]) else { continue }
            let resized: CGRect
            if type(of: list[i]) == "Knob" {
                resized = CGRect(x: r.midX * sx - r.width / 2, y: r.midY * sy - r.height / 2, width: r.width, height: r.height)
            } else {
                resized = CGRect(x: r.minX * sx, y: r.minY * sy, width: r.width * sx, height: r.height * sy)
            }
            let whole = CGRect(x: resized.minX.rounded(), y: resized.minY.rounded(),
                               width: max(1, resized.width.rounded()), height: max(1, resized.height.rounded()))
            guard whole != r else { continue }
            setRect(whole, on: &list[i])
            changed.insert(i)
        }
        var report = Report()
        var pictures = PictureFitter(load: picture)
        pictures.fit(&list, shared: true, resized: changed, report: &report)
        root.setValue(.array(list), at: listPath)
        return pictures.made
    }

    // MARK: Definitions

    /// Lay out switch segments and enlarge small controls inside one definition.
    /// Returns the indices of the entries whose bounds changed (their pictures are refitted).
    private static func fixDefinition(_ list: inout [JSON], size: CGSize, report: inout Report) -> Set<Int> {
        let container = CGRect(origin: .zero, size: size)
        var changed = Set<Int>()

        // Switches: Buttons of one group (numButtonsInGroup n), n of them.
        let buttons = list.indices.filter { type(of: list[$0]) == "Button" && groupSize(of: list[$0]) > 1 && rect(of: list[$0]) != nil }
        let groups = Dictionary(grouping: buttons) { groupSize(of: list[$0]) }
        for (n, members) in groups where members.count == n {
            let old = members.compactMap { rect(of: list[$0]) }
            let needsFix = old.contains { min($0.width, $0.height) < minTouch || !container.insetBy(dx: -1, dy: -1).contains($0) }
            guard needsFix else { continue }
            let area = old.reduce(old[0]) { $0.union($1) }
            // The lowest edge of what sits above the switch (its name), ignoring the focus frame and backgrounds.
            let top = list.indices.filter { !members.contains($0) }.compactMap { index -> CGFloat? in
                guard let r = rect(of: list[index]), type(of: list[index]) != "Focus",
                      r.height < size.height * 0.8, r.minY < area.minY, !r.intersects(area) else { return nil }
                return r.maxY
            }.max().map { $0 + 2 } ?? 0
            guard let slots = segmentRects(count: n, in: size, below: top) else { continue }

            let ordered = members.sorted { (rect(of: list[$0])?.minX ?? 0) < (rect(of: list[$1])?.minX ?? 0) }
            for (index, slot) in zip(ordered, slots) {
                guard let was = rect(of: list[index]) else { continue }
                setRect(slot, on: &list[index])
                changed.insert(index)
                // A caption inside the definition moves with its segment, centred on it.
                for label in list.indices where type(of: list[label]) == "Label" {
                    guard let r = rect(of: list[label]), coverage(of: r, by: was) > 0.5 else { continue }
                    let width = min(r.width, slot.width)
                    setRect(CGRect(x: slot.midX - width / 2, y: slot.midY - r.height / 2, width: width, height: r.height), on: &list[label])
                }
            }
            report.switches += 1
        }

        // Any other knob, slider or button in the definition: at least 48 px, inside the component.
        for index in list.indices where !changed.contains(index) {
            guard ["Knob", "Slider", "Button"].contains(type(of: list[index])), whenVisible(of: list[index]) != "WhenFocussed",
                  let r = rect(of: list[index]), min(r.width, r.height) < minTouch else { continue }
            let grown = AutoFix.conform(r, minSide: minTouch, limit: container)
            guard grown != r else { continue }
            setRect(grown, on: &list[index])
            changed.insert(index)
            report.grown += 1
        }
        return changed
    }

    // MARK: Pictures

    /// Redraws pictures that don't match their entry, reusing one new file per (picture, size).
    private struct PictureFitter {
        let load: (String) -> Data?
        var made: [String: Data] = [:]
        private var renamed: [String: String] = [:]
        private var sizes: [String: CGSize] = [:]

        init(load: @escaping (String) -> Data?) { self.load = load }

        mutating func fit(_ list: inout [JSON], shared: Bool, resized: Set<Int>, report: inout Report) {
            for index in list.indices {
                guard let bounds = rect(of: list[index]), bounds.width >= 1, bounds.height >= 1 else { continue }
                let kind = TouchFit.type(of: list[index])
                let data = list[index]["componentData"]?["data"]
                let keys: [String]
                if kind == "Button" {
                    keys = ["onImage", "offImage"]
                } else if kind == "Image", data?["imageType"]?.stringValue != "FilmStrip" {
                    keys = ["image"]
                } else { continue }

                var touched = false
                for key in keys {
                    guard let path = data?[key]?.stringValue, !path.isEmpty, path != "hit_area.png",
                          let size = size(of: path) else { continue }
                    let larger = size.width - bounds.width > 1 || size.height - bounds.height > 1
                    let different = abs(size.width - bounds.width) > 1 || abs(size.height - bounds.height) > 1
                    // Images must match exactly; a button picture is drawn centred, so smaller is fine unless
                    // its segment was just resized (then it is redrawn to fill the new segment).
                    let needed = kind == "Image" ? different : (larger || (resized.contains(index) && different))
                    guard needed else { continue }
                    let target: CGSize
                    let nineSlice: Bool
                    if kind == "Button", !shared {
                        let factor = min(bounds.width / size.width, bounds.height / size.height, 1)
                        target = CGSize(width: (size.width * factor).rounded(.down), height: (size.height * factor).rounded(.down))
                        nineSlice = false
                    } else {
                        target = CGSize(width: bounds.width.rounded(), height: bounds.height.rounded())
                        nineSlice = true
                    }
                    guard let newPath = redraw(path, to: target, nineSlice: nineSlice) else { continue }
                    list[index].setValue(.string(newPath), at: [.key("componentData"), .key("data"), .key(key)])
                    touched = true
                }
                if touched { report.pictures += 1 }
            }
        }

        private mutating func size(of path: String) -> CGSize? {
            if let known = sizes[path] { return known }
            guard let data = made[path] ?? load(path), let size = TouchFit.pixelSize(of: data) else { return nil }
            sizes[path] = size
            return size
        }

        private mutating func redraw(_ path: String, to size: CGSize, nineSlice: Bool) -> String? {
            let id = "\(path)|\(Int(size.width))x\(Int(size.height))"
            if let done = renamed[id] { return done }
            guard size.width >= 1, size.height >= 1, let data = made[path] ?? load(path),
                  let png = nineSlice ? TouchFit.nineSlice(data, to: size) : TouchFit.scaled(data, to: size) else { return nil }
            let newPath = TouchFit.sizedName(path, size)
            made[newPath] = png
            sizes[newPath] = size
            renamed[id] = newPath
            return newPath
        }
    }

    /// "studio/field-162.png" at 278 x 60 → "studio/field-162-278x60.png"; an earlier "-WxH" is replaced.
    static func sizedName(_ path: String, _ size: CGSize) -> String {
        let url = URL(fileURLWithPath: path)
        var stem = url.deletingPathExtension().lastPathComponent
        if let range = stem.range(of: #"-\d+x\d+$"#, options: .regularExpression) { stem.removeSubrange(range) }
        let name = "\(stem)-\(Int(size.width))x\(Int(size.height)).png"
        let folder = (path as NSString).deletingLastPathComponent
        return folder.isEmpty ? name : "\(folder)/\(name)"
    }

    // MARK: Drawing

    /// A picture file's size from its header, without decoding it (cheap enough for the live checks).
    static func pixelSize(at url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: width, height: height)
    }

    static func pixelSize(of png: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return CGSize(width: image.width, height: image.height)
    }

    /// The picture at `size`, nine-slice: only plain stretches change size, so corners, arrows and icons keep
    /// their shape. Along each axis the longest run of identical columns (rows) is stretched or shrunk, as a
    /// nine-patch would mark it; when there is no such run, or it is too short to absorb a shrink, the outer
    /// thirds are kept and the middle third is scaled.
    static func nineSlice(_ png: Data, to size: CGSize) -> Data? {
        guard let image = cgImage(png) else { return nil }
        let sw = CGFloat(image.width), sh = CGFloat(image.height)
        let dw = max(1, size.width.rounded()), dh = max(1, size.height.rounded())
        let pixels = rgba(image)
        let (sx, dx) = slices(source: sw, target: dw, plain: pixels.flatMap { plainRun($0, width: image.width, height: image.height, columns: true) })
        let (sy, dy) = slices(source: sh, target: dh, plain: pixels.flatMap { plainRun($0, width: image.width, height: image.height, columns: false) })
        return render(width: Int(dw), height: Int(dh)) { context in
            for row in 0..<3 {
                for column in 0..<3 {
                    let from = CGRect(x: sx[column], y: sy[row], width: sx[column + 1] - sx[column], height: sy[row + 1] - sy[row])
                    let to = CGRect(x: dx[column], y: dy[row], width: dx[column + 1] - dx[column], height: dy[row + 1] - dy[row])
                    guard from.width > 0, from.height > 0, to.width > 0, to.height > 0,
                          let piece = image.cropping(to: from) else { continue }
                    // CGImage rows run top-down; the context's origin is bottom-left.
                    context.draw(piece, in: CGRect(x: to.minX, y: dh - to.maxY, width: to.width, height: to.height))
                }
            }
        }
    }

    /// Source and target cut positions [0, a, b, end] along one axis: [a, b) is what stretches.
    private static func slices(source: CGFloat, target: CGFloat, plain: Range<Int>?) -> ([CGFloat], [CGFloat]) {
        if let plain, plain.count >= 2 {
            let a = CGFloat(plain.lowerBound), b = CGFloat(plain.upperBound)
            let middle = (b - a) + (target - source)
            if middle >= 1 { return ([0, a, b, source], [0, a, a + middle, target]) }
        }
        let cap = (min(source, target) / 3).rounded(.down)
        return ([0, cap, source - cap, source], [0, cap, target - cap, target])
    }

    /// The longest run of neighbouring columns (or rows) that are the same all along, nearest the centre on a tie.
    /// Fully transparent pixels count as equal whatever their colour.
    private static func plainRun(_ pixels: [UInt8], width: Int, height: Int, columns: Bool) -> Range<Int>? {
        let count = columns ? width : height, along = columns ? height : width
        guard count >= 3 else { return nil }
        func pixel(_ line: Int, _ i: Int) -> Int { columns ? (i * width + line) * 4 : (line * width + i) * 4 }
        func same(_ l1: Int, _ l2: Int) -> Bool {
            for i in 0..<along {
                let p = pixel(l1, i), q = pixel(l2, i)
                if pixels[p + 3] == 0, pixels[q + 3] == 0 { continue }
                for c in 0..<4 where abs(Int(pixels[p + c]) - Int(pixels[q + c])) > 3 { return false }
            }
            return true
        }
        var best: Range<Int>?
        var start = 0
        for line in 1...count {
            if line < count, same(line - 1, line) { continue }
            let run = start..<line
            if let b = best {
                let centre = Double(count) / 2
                let nearer = abs(Double(run.lowerBound + run.upperBound) / 2 - centre) < abs(Double(b.lowerBound + b.upperBound) / 2 - centre)
                if run.count > b.count || (run.count == b.count && nearer) { best = run }
            } else {
                best = run
            }
            start = line
        }
        return best
    }

    /// The picture's pixels as RGBA bytes, rows top to bottom.
    private static func rgba(_ image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? bytes : nil
    }

    /// The whole picture drawn into `size` (used for an even shrink, where the aspect is already kept).
    static func scaled(_ png: Data, to size: CGSize) -> Data? {
        guard let image = cgImage(png) else { return nil }
        let w = max(1, Int(size.width.rounded())), h = max(1, Int(size.height.rounded()))
        return render(width: w, height: h) { $0.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    }

    private static func cgImage(_ png: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func render(width: Int, height: Int, _ draw: (CGContext) -> Void) -> Data? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        draw(context)
        guard let image = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    // MARK: Entry helpers

    static func type(of entry: JSON) -> String { entry["componentData"]?["type"]?.stringValue ?? "" }

    private static func groupSize(of entry: JSON) -> Int { entry["componentData"]?["data"]?["numButtonsInGroup"]?.intValue ?? 1 }

    private static func whenVisible(of entry: JSON) -> String { entry["bounds"]?["whenVisible"]?.stringValue ?? "Always" }

    /// The entry's rectangle when its bounds are absolute (others are laid out by the MPC and left alone).
    static func rect(of entry: JSON) -> CGRect? {
        guard (entry["bounds"]?["boundsType"]?.stringValue ?? "Absolute") == "Absolute",
              let text = entry["bounds"]?["bounds"]?.stringValue else { return nil }
        return RectString.parse(text)
    }

    private static func setRect(_ rect: CGRect, on entry: inout JSON) {
        entry.setValue(.string(RectString.format(rect)), at: [.key("bounds"), .key("bounds")])
    }

    /// How much of `rect` lies inside `other` (0…1).
    private static func coverage(of rect: CGRect, by other: CGRect) -> CGFloat {
        let overlap = rect.intersection(other)
        guard !overlap.isNull, rect.width > 0, rect.height > 0 else { return 0 }
        return overlap.width * overlap.height / (rect.width * rect.height)
    }

    /// The size a definition's entries span, for a definition that is never placed.
    private static func extent(of list: [JSON]) -> CGSize {
        let rects = list.compactMap(rect(of:))
        guard let first = rects.first else { return .zero }
        let union = rects.reduce(first) { $0.union($1) }
        return CGSize(width: union.maxX, height: union.maxY)
    }
}
