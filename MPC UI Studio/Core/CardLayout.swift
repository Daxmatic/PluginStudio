//
//  CardLayout.swift
//  MPC UI Studio
//
//  Lays out the parts inside a card (a shared component) when the card changes size, by the plugin SDK's
//  own rules instead of plain scaling (gen_ui.py, docs/ui-design.md 2.3, preview_ui.py):
//
//    - the card's surfaces (focus ring, background, a hit area over the whole card) fill the card, keeping
//      their own margins;
//    - nothing else comes nearer than 4 px to the card's edge (gen_ui.py FOCUS_INSET: the focus ring);
//    - a knob card is laid out like the SDK's: the knob at its own size, centred top to bottom and at most
//      15 px from the left, then 12 px, then the name and value filling the rest (12 px from the right);
//    - a fader card: the name / value row on top, the fader under it 15 px from either side, keeping its
//      gap to the bottom. A slider stretches; a film-strip fader keeps its width and is centred;
//    - any other card is scaled as before, then every part is pulled back inside the 4 px edge;
//    - parts that did not overlap before must not overlap after: that, and anything that cannot fit
//      (a film strip larger than the card), is reported rather than squeezed.
//
//  Film strips (knobs, film-strip faders) are drawn at a fixed size, so they are placed, never stretched.
//

import CoreGraphics
import Foundation

nonisolated enum CardLayout {

    /// The card's outer ring holds nothing (gen_ui.py FOCUS_INSET).
    static let edge: CGFloat = 4
    /// Content inset of the SDK's own cards.
    static let inset: CGFloat = 15
    /// From a knob to its text, and from the text to the card's right edge (gen_ui.py knob_component).
    static let knobGap: CGFloat = 12
    static let textRight: CGFloat = 12
    /// A part covering this much of the card is one of the card's surfaces.
    static let surfaceCoverage: CGFloat = 0.8

    /// One entry of a card, as far as layout is concerned.
    struct Part: Equatable {
        var name: String
        var type: String
        /// Nil for bounds the MPC lays out itself; those are left alone.
        var rect: CGRect?
        /// True when the entry's picture can't be stretched (a knob, or a film-strip fader drawn by a Knob).
        var fixedSize: Bool { type == "Knob" }
        var isFader: Bool { type == "Slider" || (type == "Knob" && (rect.map { $0.width >= 2 * $0.height } ?? false)) }
    }

    enum Kind: Equatable { case knob, fader, other }

    struct Result: Equatable {
        var kind: Kind
        /// The new rectangle of every part with absolute bounds (same order as the input; nil where it had none).
        var rects: [CGRect?]
        /// What could not be met, in words.
        var problems: [String]
    }

    // MARK: Layout

    static func layout(_ parts: [Part], from old: CGSize, to new: CGSize) -> Result {
        guard old.width > 0, old.height > 0, new.width > 0, new.height > 0 else {
            return Result(kind: .other, rects: parts.map(\.rect), problems: [])
        }
        let card = CGRect(origin: .zero, size: old)
        let surfaces = Set(parts.indices.filter { isSurface(parts[$0], in: card) })
        let content = parts.indices.filter { parts[$0].rect != nil && !surfaces.contains($0) }

        var rects = parts.map(\.rect)
        var problems: [String] = []
        for i in surfaces { rects[i] = keepingMargins(parts[i].rect!, from: old, to: new) }

        let kind = kind(of: parts, content: content)
        switch kind {
        case .knob: layOutKnobCard(parts, content: content, from: old, to: new, into: &rects, problems: &problems)
        case .fader: layOutFaderCard(parts, content: content, from: old, to: new, into: &rects, problems: &problems)
        case .other: scaleAndContain(parts, content: content, from: old, to: new, into: &rects, problems: &problems)
        }

        // Rounded to whole pixels.
        for i in rects.indices { rects[i] = rects[i].map(whole) }

        // Parts that were apart must stay apart.
        for (n, i) in content.enumerated() {
            for j in content[(n + 1)...] {
                guard let a0 = parts[i].rect, let b0 = parts[j].rect, let a = rects[i], let b = rects[j] else { continue }
                if !overlaps(a0, b0), overlaps(a, b) {
                    problems.append("“\(parts[i].name)” and “\(parts[j].name)” overlap at \(Int(new.width)) × \(Int(new.height))")
                }
            }
        }
        return Result(kind: kind, rects: rects, problems: problems)
    }

    /// Which SDK template the card follows, judged from its content (not its surfaces).
    static func kind(of parts: [Part], content: [Int]) -> Kind {
        let controls = content.filter { parts[$0].type != "Label" }
        let labels = content.filter { parts[$0].type == "Label" }
        guard controls.count == 1, let control = parts[controls[0]].rect, !labels.isEmpty else { return .other }
        let part = parts[controls[0]]
        if part.isFader {
            // The name / value row sits above the fader.
            return labels.allSatisfy { (parts[$0].rect?.maxY ?? .infinity) <= control.midY } ? .fader : .other
        }
        if part.type == "Knob" {
            // The text column sits to the right of the knob.
            return labels.allSatisfy { (parts[$0].rect?.minX ?? -.infinity) >= control.midX } ? .knob : .other
        }
        return .other
    }

    private static func layOutKnobCard(_ parts: [Part], content: [Int], from old: CGSize, to new: CGSize,
                                       into rects: inout [CGRect?], problems: inout [String]) {
        guard let k = content.first(where: { parts[$0].type == "Knob" }), let knob = parts[k].rect else { return }
        let ky = ((new.height - knob.height) / 2).rounded(.down)
        if ky < edge { problems.append("“\(parts[k].name)” (\(Int(knob.height)) px) is too tall for a \(Int(new.height)) px card") }
        let kx = max(edge, min(inset, ky))
        rects[k] = CGRect(x: kx, y: ky, width: knob.width, height: knob.height)

        let textLeft = kx + knob.width + knobGap
        let textRight = new.width - Self.textRight
        if textRight - textLeft < 24 {
            problems.append("“\(parts[k].name)” leaves no room for its text in a \(Int(new.width)) px card")
        }
        let labels = content.filter { $0 != k }
        let dy = (new.height - old.height) / 2
        place(labels, of: parts, across: textLeft...max(textLeft + 1, textRight), height: new.height, shiftY: dy, into: &rects)
    }

    private static func layOutFaderCard(_ parts: [Part], content: [Int], from old: CGSize, to new: CGSize,
                                        into rects: inout [CGRect?], problems: inout [String]) {
        guard let f = content.first(where: { parts[$0].isFader }), let fader = parts[f].rect else { return }
        let bottomGap = min(max(old.height - fader.maxY, edge), inset)
        let y = new.height - bottomGap - fader.height
        let x: CGFloat, width: CGFloat
        if parts[f].fixedSize {
            width = fader.width
            x = ((new.width - width) / 2).rounded(.down)
            if x < edge { problems.append("“\(parts[f].name)” (\(Int(width)) px) is too wide for a \(Int(new.width)) px card") }
        } else {
            x = inset
            width = new.width - 2 * inset
        }
        if y < edge { problems.append("“\(parts[f].name)” is too tall for a \(Int(new.height)) px card") }
        rects[f] = CGRect(x: x, y: y, width: width, height: fader.height)

        let labels = content.filter { $0 != f }
        place(labels, of: parts, across: inset...(new.width - inset), height: new.height, shiftY: 0, into: &rects)
    }

    /// Labels keep their arrangement (stacked or side by side), mapped across `span`, moved by `shiftY` and kept
    /// inside the card's edge.
    private static func place(_ labels: [Int], of parts: [Part], across span: ClosedRange<CGFloat>, height: CGFloat,
                              shiftY: CGFloat, into rects: inout [CGRect?]) {
        let old = labels.compactMap { parts[$0].rect }
        guard let left = old.map(\.minX).min(), let right = old.map(\.maxX).max(), right > left else { return }
        let scale = (span.upperBound - span.lowerBound) / (right - left)
        for i in labels {
            guard let r = parts[i].rect else { continue }
            let h = min(r.height, height - 2 * edge)
            let y = min(max(r.minY + shiftY, edge), height - edge - h)
            rects[i] = CGRect(x: span.lowerBound + (r.minX - left) * scale, y: y, width: r.width * scale, height: h)
        }
    }

    /// The old behaviour (positions follow the box, film strips keep their size), then every part pulled inside
    /// the card's edge: larger than the inner box, it is narrowed (film strips can't be, and are reported).
    private static func scaleAndContain(_ parts: [Part], content: [Int], from old: CGSize, to new: CGSize,
                                        into rects: inout [CGRect?], problems: inout [String]) {
        let sx = new.width / old.width, sy = new.height / old.height
        let inner = CGRect(origin: .zero, size: new).insetBy(dx: edge, dy: edge)
        for i in content {
            guard let r = parts[i].rect else { continue }
            var moved = parts[i].fixedSize
                ? CGRect(x: r.midX * sx - r.width / 2, y: r.midY * sy - r.height / 2, width: r.width, height: r.height)
                : CGRect(x: r.minX * sx, y: r.minY * sy, width: r.width * sx, height: r.height * sy)
            if moved.width > inner.width {
                if parts[i].fixedSize { problems.append("“\(parts[i].name)” (\(Int(r.width)) px) is wider than the card allows") }
                else { moved.size.width = inner.width }
            }
            if moved.height > inner.height {
                if parts[i].fixedSize { problems.append("“\(parts[i].name)” (\(Int(r.height)) px) is taller than the card allows") }
                else { moved.size.height = inner.height }
            }
            moved.origin.x = min(max(moved.minX, inner.minX), max(inner.minX, inner.maxX - moved.width))
            moved.origin.y = min(max(moved.minY, inner.minY), max(inner.minY, inner.maxY - moved.height))
            rects[i] = moved
        }
    }

    // MARK: Helpers

    static func isSurface(_ part: Part, in card: CGRect) -> Bool {
        guard let r = part.rect else { return false }
        if part.type == "Focus" { return true }
        guard part.type != "Knob", part.type != "Slider", part.type != "Label" else { return false }
        let covered = r.intersection(card)
        guard !covered.isNull, card.width > 0, card.height > 0 else { return false }
        return covered.width * covered.height >= surfaceCoverage * card.width * card.height
    }

    /// A surface keeps its distance to each edge of the card; one that hung outside the card comes inside it.
    private static func keepingMargins(_ r: CGRect, from old: CGSize, to new: CGSize) -> CGRect {
        let left = max(0, r.minX), top = max(0, r.minY)
        let right = max(0, old.width - r.maxX), bottom = max(0, old.height - r.maxY)
        return CGRect(x: left, y: top, width: max(1, new.width - left - right), height: max(1, new.height - top - bottom))
    }

    /// Whole pixels, rounding the edges (not the size), so a part that fits still fits after rounding.
    private static func whole(_ r: CGRect) -> CGRect {
        let x = r.minX.rounded(), y = r.minY.rounded()
        return CGRect(x: x, y: y, width: max(1, r.maxX.rounded() - x), height: max(1, r.maxY.rounded() - y))
    }

    /// Overlapping by more than a pixel each way (touching edges don't count).
    static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let i = a.intersection(b)
        return !i.isNull && i.width > 1 && i.height > 1
    }

    /// Parts of `part` that stick out of `card` by more than a pixel, as the largest overhang in px (0 when inside).
    static func overhang(of part: CGRect, outside card: CGRect) -> CGFloat {
        max(card.minX - part.minX, card.minY - part.minY, part.maxX - card.maxX, part.maxY - card.maxY, 0)
    }
}
