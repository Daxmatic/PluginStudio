//
//  CanvasRenderer.swift
//  MPC UI Studio
//
//  Draws a skin tab the way the MPC would show it: film-strip knobs, button
//  images, sliders, labels and backgrounds.  Controls without artwork get a
//  neutral stand-in so every widget is visible and selectable.
//

import SwiftUI

enum CanvasRenderer {

    struct Context {
        let skin: SkinDocument
        let images: ImageCache
        let tab: SkinTab
        let zoom: CGFloat
        let showQLinkBounds: Bool
        let showSidebarZone: Bool
        /// True while the Q-Links panel is open: the focus frames are what gets edited, widgets are only shown.
        var editFrames = false
        /// The rubber band being dragged over empty canvas to select widgets.
        var marquee: CGRect? = nil
        /// Live values when Play mode is on; nil = the static edit-mode look.
        var play: PlayState? = nil
    }

    /// Normalised value for a widget: live in Play mode, otherwise the fixed sample 0.62.
    private static func value(of node: SceneNode, _ c: Context) -> Double {
        guard let play = c.play, let index = PlayState.parameterIndex(of: node, in: c.tab.nodes) else { return 0.62 }
        return play.value(for: index, params: c.skin.params)
    }

    private static func parameter(of node: SceneNode, _ c: Context) -> PluginParameter? {
        PlayState.parameterIndex(of: node, in: c.tab.nodes).flatMap { c.skin.params.parameter(at: $0) }
    }

    // MARK: Whole tab

    static func draw(_ c: Context, in ctx: inout GraphicsContext) {
        let area = c.tab.canvas

        // Background colour, then image.
        let bg = c.tab.backgroundColour.map(ARGB.color) ?? .black
        ctx.fill(Path(area), with: .color(bg == .clear ? .black : bg))
        if let name = c.tab.backgroundImage, let url = c.skin.imageURL(name), let image = c.images.image(at: url) {
            drawImage(image, in: area, fit: .stretch, ctx: &ctx)
        }

        for node in c.tab.nodes where !node.isContainer && node.whenVisible != "WhenFocussed" && !c.skin.isHidden(node) {
            draw(node, c, in: &ctx)
        }

        // The Q-Link sidebar is hardware; desktop layouts have none.
        if c.showSidebarZone, !c.skin.file.isDesktop {
            let zone = CGRect(x: MPCScreen.qlinkSidebarX, y: 0, width: area.width - MPCScreen.qlinkSidebarX, height: area.height)
            ctx.fill(Path(zone), with: .color(.orange.opacity(0.08)))
            ctx.stroke(Path { $0.move(to: CGPoint(x: zone.minX, y: 0)); $0.addLine(to: CGPoint(x: zone.minX, y: area.height)) },
                       with: .color(.orange.opacity(0.5)), style: StrokeStyle(lineWidth: 1 / c.zoom, dash: [6 / c.zoom, 4 / c.zoom]))
        }
        if c.editFrames {
            drawFrameEditor(c, in: &ctx)
        } else if c.showQLinkBounds {
            for rect in c.tab.qlinkBounds {
                ctx.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(.orange.opacity(0.55)),
                           style: StrokeStyle(lineWidth: 1.5 / c.zoom, dash: [8 / c.zoom, 5 / c.zoom]))
            }
        }
        if c.play == nil, !c.editFrames { drawSelection(c, in: &ctx) }
        if let band = c.marquee {
            ctx.fill(Path(band), with: .color(.accentColor.opacity(0.10)))
            ctx.stroke(Path(band), with: .color(.accentColor), style: StrokeStyle(lineWidth: 1 / c.zoom, dash: [4 / c.zoom, 3 / c.zoom]))
        }
    }

    // MARK: Selection

    enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        func point(in r: CGRect) -> CGPoint {
            switch self {
            case .topLeft: CGPoint(x: r.minX, y: r.minY)
            case .top: CGPoint(x: r.midX, y: r.minY)
            case .topRight: CGPoint(x: r.maxX, y: r.minY)
            case .right: CGPoint(x: r.maxX, y: r.midY)
            case .bottomRight: CGPoint(x: r.maxX, y: r.maxY)
            case .bottom: CGPoint(x: r.midX, y: r.maxY)
            case .bottomLeft: CGPoint(x: r.minX, y: r.maxY)
            case .left: CGPoint(x: r.minX, y: r.midY)
            }
        }

        /// New rectangle after dragging this handle by `delta`.
        func resized(_ r: CGRect, by d: CGSize, minimum: CGFloat = 8) -> CGRect {
            var minX = r.minX, minY = r.minY, maxX = r.maxX, maxY = r.maxY
            switch self {
            case .topLeft: minX += d.width; minY += d.height
            case .top: minY += d.height
            case .topRight: maxX += d.width; minY += d.height
            case .right: maxX += d.width
            case .bottomRight: maxX += d.width; maxY += d.height
            case .bottom: maxY += d.height
            case .bottomLeft: minX += d.width; maxY += d.height
            case .left: minX += d.width
            }
            if maxX - minX < minimum { if self == .left || self == .topLeft || self == .bottomLeft { minX = maxX - minimum } else { maxX = minX + minimum } }
            if maxY - minY < minimum { if self == .top || self == .topLeft || self == .topRight { minY = maxY - minimum } else { maxY = minY + minimum } }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    static func handleSize(zoom: CGFloat) -> CGFloat { 9 / zoom }

    static func handle(at point: CGPoint, in rect: CGRect, zoom: CGFloat) -> Handle? {
        let tolerance = 9 / zoom
        return Handle.allCases.first { h in
            let p = h.point(in: rect)
            return abs(p.x - point.x) <= tolerance && abs(p.y - point.y) <= tolerance
        }
    }

    /// The Q-Link focus frames as yellow areas; the selected one shows its handles.
    private static func drawFrameEditor(_ c: Context, in ctx: inout GraphicsContext) {
        let line = 2 / c.zoom
        for (i, rect) in c.tab.qlinkBounds.enumerated() {
            let selected = c.skin.frameSelection.contains(i)
            let shape = Path(roundedRect: rect, cornerRadius: 6)
            ctx.fill(shape, with: .color(.yellow.opacity(selected ? 0.14 : 0.05)))
            ctx.stroke(shape, with: .color(.yellow.opacity(selected ? 1 : 0.7)),
                       style: StrokeStyle(lineWidth: line, dash: selected ? [] : [8 / c.zoom, 5 / c.zoom]))
            let label = Text("Area \(i + 1)").font(.system(size: 11 / c.zoom, weight: .bold)).foregroundColor(.black)
            let chip = CGRect(x: rect.minX + 4 / c.zoom, y: rect.minY + 4 / c.zoom, width: 52 / c.zoom, height: 16 / c.zoom)
            ctx.fill(Path(roundedRect: chip, cornerRadius: 3 / c.zoom), with: .color(.yellow))
            ctx.draw(label, at: CGPoint(x: chip.midX, y: chip.midY))
        }
        // One selected area shows its own handles; several show handles around the outline that holds them all.
        let chosen = c.skin.frameSelection.sorted().filter { c.tab.qlinkBounds.indices.contains($0) }.map { c.tab.qlinkBounds[$0] }
        if let first = chosen.first {
            let outline = chosen.dropFirst().reduce(first) { $0.union($1) }
            if chosen.count > 1 {
                ctx.stroke(Path(outline), with: .color(.yellow), style: StrokeStyle(lineWidth: line, dash: [3 / c.zoom, 3 / c.zoom]))
            }
            let s = handleSize(zoom: c.zoom)
            for h in Handle.allCases {
                let p = h.point(in: outline)
                let box = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
                ctx.fill(Path(box), with: .color(.white))
                ctx.stroke(Path(box), with: .color(.yellow), lineWidth: 1.5 / c.zoom)
            }
        }
    }

    private static func drawSelection(_ c: Context, in ctx: inout GraphicsContext) {
        let selected = c.skin.selectedNodes
        let line = 1.5 / c.zoom
        for node in selected {
            ctx.stroke(Path(node.rect), with: .color(.accentColor), lineWidth: line)
            ctx.fill(Path(node.rect), with: .color(.accentColor.opacity(0.08)))
        }
        if selected.count == 1, let node = selected.first, c.skin.canMove(node) {
            let s = handleSize(zoom: c.zoom)
            for h in Handle.allCases {
                let p = h.point(in: node.rect)
                let box = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
                ctx.fill(Path(box), with: .color(.white))
                ctx.stroke(Path(box), with: .color(.accentColor), lineWidth: line)
            }
        }
    }

    // MARK: Nodes

    private static func draw(_ node: SceneNode, _ c: Context, in ctx: inout GraphicsContext) {
        switch node.type {
        case "Image": drawImageWidget(node, c, &ctx)
        case "Knob": drawKnob(node, c, &ctx)
        case "Slider": drawSlider(node, c, &ctx)
        case "Label": drawLabel(node, c, &ctx)
        case "Button": drawButton(node, c, &ctx)
        case "Envelope": drawEnvelope(node, c, &ctx)
        case "Focus": drawGroupOutline(node, &ctx)
        default: placeholder(node, &ctx)
        }
    }

    /// A colour-by-group outline: the always-visible Focus widget draws only its outline.
    private static func drawGroupOutline(_ node: SceneNode, _ ctx: inout GraphicsContext) {
        guard node.isGroupOutline, let colour = node.data["outlineColour"]?.stringValue else { return }
        let width = node.data["outlineThickness"]?.doubleValue ?? 1
        ctx.stroke(Path(node.rect.insetBy(dx: width / 2, dy: width / 2)), with: .color(ARGB.color(colour)), lineWidth: width)
    }

    /// The MPC's draggable envelope: the curve of the four stages (their parameter values in play mode, a sample otherwise).
    private static func drawEnvelope(_ node: SceneNode, _ c: Context, _ ctx: inout GraphicsContext) {
        let data = node.data
        guard data["envelopeType"]?.stringValue == "ADSR" else { placeholder(node, &ctx); return }
        let r = node.rect
        ctx.fill(Path(r), with: .color(ARGB.color(data["backgroundColour"]?.stringValue)))
        let values = EnvelopeShape.adsrKeys.enumerated().map { n, key -> Double in
            guard let play = c.play, let index = data[key]?.stringValue.flatMap(ParameterTable.parameterIndex(of:)) else {
                return EnvelopeShape.sample[n]
            }
            return play.value(for: index, params: c.skin.params)
        }
        let points = EnvelopeShape.adsrPoints(in: r, values: values)
        guard let first = points.first, let last = points.last else { return }
        var curve = Path()
        curve.move(to: first)
        points.dropFirst().forEach { curve.addLine(to: $0) }
        var area = curve
        area.addLine(to: CGPoint(x: last.x, y: r.maxY - 8))
        area.addLine(to: CGPoint(x: first.x, y: r.maxY - 8))
        ctx.fill(area, with: .color(ARGB.color(data["fillColour"]?.stringValue)))
        ctx.stroke(curve, with: .color(ARGB.color(data["lineColour"]?.stringValue)),
                   style: StrokeStyle(lineWidth: CGFloat(data["lineWidth"]?.intValue ?? 3), lineJoin: .round))
        let w = CGFloat(data["handleWidth"]?.intValue ?? 15) * 0.6, h = CGFloat(data["handleHeight"]?.intValue ?? 10) * 0.6
        for p in points.dropFirst().dropLast() {
            let dot = Path(ellipseIn: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h))
            ctx.fill(dot, with: .color(ARGB.color(data["handleFillColour"]?.stringValue)))
            ctx.stroke(dot, with: .color(ARGB.color(data["handleLineColour"]?.stringValue)), lineWidth: 2)
        }
        if data["envelopeStyle"]?.stringValue == "WithHeader", let name = data["envelopeName"]?.stringValue {
            let title = ctx.resolve(Text(name).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ARGB.color(data["highlightColour"]?.stringValue)))
            ctx.draw(title, at: CGPoint(x: r.minX + 10, y: r.minY + 12), anchor: .leading)
        }
    }

    private static func placeholder(_ node: SceneNode, _ ctx: inout GraphicsContext) {
        ctx.fill(Path(roundedRect: node.rect, cornerRadius: 6), with: .color(.gray.opacity(0.12)))
        ctx.stroke(Path(roundedRect: node.rect, cornerRadius: 6), with: .color(.gray.opacity(0.55)),
                   style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
        let text = ctx.resolve(Text(node.type).font(.system(size: 13, weight: .medium)).foregroundStyle(.gray))
        ctx.draw(text, at: CGPoint(x: node.rect.midX, y: node.rect.midY), anchor: .center)
    }

    private enum Fit { case stretch, aspect, native }

    private static func drawImage(_ image: CGImage, in rect: CGRect, fit: Fit, ctx: inout GraphicsContext) {
        var target = rect
        let size = CGSize(width: image.width, height: image.height)
        switch fit {
        case .stretch: break
        case .native:
            target = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        case .aspect:
            let scale = min(rect.width / size.width, rect.height / size.height)
            let w = size.width * scale, h = size.height * scale
            target = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
        }
        ctx.draw(Image(decorative: image, scale: 1).interpolation(.high), in: target)
    }

    private static func image(_ name: String?, _ c: Context) -> CGImage? {
        guard let name, let url = c.skin.imageURL(name) else { return nil }
        return c.images.image(at: url)
    }

    private static func drawImageWidget(_ node: SceneNode, _ c: Context, _ ctx: inout GraphicsContext) {
        let data = node.data
        if let colour = data["colour"]?.stringValue, colour != "0", !colour.isEmpty {
            ctx.fill(Path(node.rect), with: .color(ARGB.color(colour)))
        }
        guard let name = data["image"]?.stringValue, !name.isEmpty, let url = c.skin.imageURL(name) else { return }
        if data["imageType"]?.stringValue == "FilmStrip", let frames = data["numFrames"]?.intValue, frames > 1,
           let frame = c.images.frame(at: url, index: 0, count: frames) {
            drawImage(frame, in: node.rect, fit: .stretch, ctx: &ctx)
        } else if let image = c.images.image(at: url) {
            drawImage(image, in: node.rect, fit: .stretch, ctx: &ctx)
        }
    }

    private static func drawKnob(_ node: SceneNode, _ c: Context, _ ctx: inout GraphicsContext) {
        let data = node.data
        let type = data["knobType"]?.stringValue ?? "GenericLegacy"
        switch type {
        case "FilmStrip":
            let frames = max(1, data["numFrames"]?.intValue ?? 1)
            let index = PlayState.frameIndex(value: value(of: node, c), frames: frames)
            if let name = data["filmStrip"]?.stringValue, let url = c.skin.imageURL(name),
               let frame = c.images.frame(at: url, index: index, count: frames) {
                drawImage(frame, in: node.rect, fit: .aspect, ctx: &ctx)
            } else { placeholder(node, &ctx) }
        case "RotatingImage":
            if let bg = image(data["backgroundImage"]?.stringValue, c) { drawImage(bg, in: node.rect, fit: .native, ctx: &ctx) }
            if let fg = image(data["foregroundImage"]?.stringValue, c) {
                // Sweep the foreground through the usual 270° knob travel.
                var rotated = ctx
                let centre = CGPoint(x: node.rect.midX, y: node.rect.midY)
                rotated.translateBy(x: centre.x, y: centre.y)
                rotated.rotate(by: .degrees(-135 + 270 * value(of: node, c)))
                rotated.translateBy(x: -centre.x, y: -centre.y)
                drawImage(fg, in: node.rect, fit: .native, ctx: &rotated)
            }
        case "ValueSlider":
            drawText(PlayState.displayText(value: value(of: node, c), parameter: parameter(of: node, c)),
                     style: data["textStyle"], in: node.rect, &ctx)
        default:
            genericKnob(in: node.rect, value: value(of: node, c), text: PlayState.displayText(value: value(of: node, c), parameter: parameter(of: node, c)), &ctx)
        }
    }

    /// The MPC-style stand-in for its built-in generic knob.
    private static func genericKnob(in rect: CGRect, value: Double, text: String, _ ctx: inout GraphicsContext) {
        let d = min(rect.width, rect.height) * 0.62
        let centre = CGPoint(x: rect.midX, y: rect.midY - rect.height * 0.08)
        let r = d / 2
        func arc(_ from: Double, _ to: Double) -> Path {
            Path { $0.addArc(center: centre, radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false) }
        }
        let style = StrokeStyle(lineWidth: max(3, r * 0.16), lineCap: .round)
        ctx.stroke(arc(135, 405), with: .color(.gray.opacity(0.4)), style: style)
        ctx.stroke(arc(135, 135 + 270 * max(0.001, value)), with: .color(Color(red: 0.91, green: 0.12, blue: 0.25)), style: style)
        let value = ctx.resolve(Text(text).font(.system(size: max(11, r * 0.45), weight: .medium)).foregroundStyle(.white))
        ctx.draw(value, at: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.12), anchor: .center)
    }

    private static func drawSlider(_ node: SceneNode, _ c: Context, _ ctx: inout GraphicsContext) {
        let data = node.data
        let type = data["sliderType"]?.stringValue ?? "GenericLegacy"
        let vertical = data["direction"]?.stringValue == "Vertical"
        let t = value(of: node, c)
        switch type {
        case "ColourBar":
            let r = node.rect
            ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(ARGB.color(data["backgroundColour"]?.stringValue)))
            let fill = vertical
                ? CGRect(x: r.minX, y: r.maxY - r.height * t, width: r.width, height: r.height * t)
                : CGRect(x: r.minX, y: r.minY, width: r.width * t, height: r.height)
            ctx.fill(Path(roundedRect: fill, cornerRadius: 4), with: .color(ARGB.color(data["valueColour"]?.stringValue)))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 4), with: .color(ARGB.color(data["outlineColour"]?.stringValue)), lineWidth: 1)
        case "TrackAndThumb":
            if let reveal = image(data["revealedImage"]?.stringValue, c) {
                drawImage(reveal, in: node.rect, fit: .stretch, ctx: &ctx)
            }
            if let thumb = image(data["thumbImage"]?.stringValue, c) {
                let w = CGFloat(thumb.width), h = CGFloat(thumb.height)
                let origin: CGPoint = vertical
                    ? CGPoint(x: node.rect.midX - w / 2, y: node.rect.maxY - h - (node.rect.height - h) * t)
                    : CGPoint(x: node.rect.minX + (node.rect.width - w) * t, y: node.rect.midY - h / 2)
                drawImage(thumb, in: CGRect(origin: origin, size: CGSize(width: w, height: h)), fit: .stretch, ctx: &ctx)
            } else { placeholder(node, &ctx) }
        default:
            // The MPC's plain name + value bar.
            let r = node.rect
            ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(.gray.opacity(0.18)))
            let bar = CGRect(x: r.minX + 6, y: r.maxY - 18, width: (r.width - 12), height: 8)
            ctx.fill(Path(roundedRect: bar, cornerRadius: 4), with: .color(.gray.opacity(0.4)))
            ctx.fill(Path(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * t, height: bar.height), cornerRadius: 4),
                     with: .color(Color(red: 0.91, green: 0.12, blue: 0.25)))
            let label = ctx.resolve(Text("PARAMETER").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)))
            ctx.draw(label, at: CGPoint(x: r.minX + 8, y: r.minY + 14), anchor: .leading)
        }
    }

    private static func drawButton(_ node: SceneNode, _ c: Context, _ ctx: inout GraphicsContext) {
        let data = node.data
        let group = data["numButtonsInGroup"]?.intValue ?? 1
        let id = data["buttonId"]?.intValue ?? 1
        // Edit mode: the first segment of a radio group is lit; toggles show their off state.
        var lit = group > 1 ? id == 0 : false
        if c.play != nil, PlayState.parameterIndex(of: node, in: c.tab.nodes) != nil {
            let v = value(of: node, c)
            lit = group > 1 ? PlayState.selectedSegment(value: v, group: group) == id : v >= 0.5
        }
        let name = lit ? data["onImage"]?.stringValue : data["offImage"]?.stringValue
        if let image = image(name, c) {
            drawImage(image, in: node.rect, fit: .native, ctx: &ctx)
        } else if name == nil || name?.isEmpty == true {
            placeholder(node, &ctx)
        } else {
            // Referenced image is missing on disk.
            ctx.stroke(Path(node.rect), with: .color(.red.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }

    private static func drawLabel(_ node: SceneNode, _ c: Context, _ ctx: inout GraphicsContext) {
        let data = node.data
        let text: String
        switch data["type"]?.stringValue {
        case "Text": text = data["text"]?.stringValue ?? ""
        case "Value": text = c.play == nil ? "0.62" : PlayState.displayText(value: value(of: node, c), parameter: parameter(of: node, c))
        default:
            text = PlayState.parameterIndex(of: node, in: c.tab.nodes).map { c.skin.params.parameter(at: $0)?.name ?? "Parameter \($0)" }
                ?? node.handle.map { c.skin.params.displayName(forHandle: $0) } ?? "Name"
        }
        drawText(text, style: data["textStyle"], in: node.rect, &ctx)
    }

    private static func drawText(_ string: String, style: JSON?, in rect: CGRect, _ ctx: inout GraphicsContext) {
        let height = style?["font"]?["height"]?.doubleValue ?? 24
        let weightName = style?["font"]?["style"]?.stringValue ?? "Regular"
        let weight: Font.Weight = weightName.contains("Bold") ? .bold : weightName.contains("Semi") ? .semibold
            : weightName.contains("Light") ? .light : weightName.contains("Thin") ? .thin : .regular
        let colour = ARGB.color(style?["colour"]?.stringValue)
        let justification = style?["justification"]?.stringValue ?? "horizontallyCentred verticallyCentred"
        var shown = string
        switch style?["case"]?.stringValue {
        case "Upper Case": shown = string.uppercased()
        case "Lower Case": shown = string.lowercased()
        default: break
        }
        let resolved = ctx.resolve(Text(shown).font(.system(size: max(6, height * 0.76), weight: weight)).foregroundStyle(colour == .clear ? .white : colour))
        let anchor: UnitPoint, x: CGFloat
        if justification.contains("left") { anchor = .leading; x = rect.minX }
        else if justification.contains("right") { anchor = .trailing; x = rect.maxX }
        else { anchor = .center; x = rect.midX }
        ctx.draw(resolved, at: CGPoint(x: x, y: rect.midY), anchor: anchor)
    }
}
