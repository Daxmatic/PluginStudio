//
//  CanvasView.swift
//  MPC UI Studio
//
//  The editing surface: select, drag, resize, nudge, delete and duplicate
//  controls on a 1280 × 628 tab, with library items droppable from the panel.
//

import AppKit
import SwiftUI

struct CanvasView: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let zoom: CGFloat
    let showQLinkBounds: Bool
    let showSidebarZone: Bool
    /// The Q-Links panel is open: drag and resize the focus frames instead of the widgets.
    var editFrames = false
    /// Non-nil while Play mode is on: the canvas operates controls instead of editing.
    var play: PlayState? = nil

    private struct PlayDrag {
        let node: SceneNode
        let parameter: Int
        let start: Double
        /// Set for a double-click that opened an overlay: the rest of the drag does nothing.
        var inert = false
    }

    private enum DragMode {
        case move(applied: CGSize)
        case resize(CanvasRenderer.Handle, original: CGRect, id: String)
        case frameMove(moving: Set<Int>, all: [CGRect])
        case frameGroupResize(CanvasRenderer.Handle, group: Set<Int>, outline: CGRect, all: [CGRect])
        case frameMarquee(start: CGPoint, base: Set<Int>)
        case frameResize(CanvasRenderer.Handle, index: Int, original: CGRect, all: [CGRect])
        case marquee(start: CGPoint, base: Set<String>)
        case none
    }

    @State private var dragMode: DragMode?
    @State private var playDrag: PlayDrag?
    @State private var frameUndoMark = 0
    @State private var frameChanged = false
    @State private var marquee: CGRect?
    @AppStorage("qlinkFramesAutoFit") private var autoFit = true
    @FocusState private var focused: Bool

    var body: some View {
        // Reading these makes the canvas redraw on every document change.
        let revision = skin.revision
        let selection = skin.selection
        let tab = skin.currentTab
        let playRevision = play?.revision ?? 0

        ScrollView([.horizontal, .vertical]) {
            ZStack {
                if let tab {
                    Canvas { ctx, _ in
                        _ = (revision, selection, playRevision)
                        var ctx = ctx
                        ctx.scaleBy(x: zoom, y: zoom)
                        CanvasRenderer.draw(
                            .init(skin: skin, images: model.images, tab: tab, zoom: zoom,
                                  showQLinkBounds: showQLinkBounds, showSidebarZone: showSidebarZone,
                                  editFrames: editFrames && play == nil, marquee: marquee, play: play),
                            in: &ctx)
                    }
                    .frame(width: tab.canvas.width * zoom, height: tab.canvas.height * zoom)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                    .gesture(dragGesture)
                    .overlay {
                        if let play, let open = play.overlay {
                            PlayOverlayView(overlay: open, play: play, params: skin.params,
                                            size: CGSize(width: tab.canvas.width * zoom, height: tab.canvas.height * zoom))
                        }
                    }
                    .dropDestination(for: String.self) { ids, location in
                        drop(ids: ids, at: location)
                    }
                }
            }
            .padding(40)
            .frame(minWidth: 0, minHeight: 0)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in handleKey(press) }
        .onAppear { focused = true }
        // Picking something in the Layers or Components list hands the keyboard back to the canvas, so the arrow
        // keys nudge what you picked (Shift = 10 px) instead of walking down the list.
        .onChange(of: skin.selection) { focused = true }
    }

    // MARK: Gestures

    // MARK: Play mode

    /// Topmost control (knob, slider or button) under a point.
    private func playTarget(at point: CGPoint) -> SceneNode? {
        skin.currentTab?.nodes.last {
            !$0.isContainer && !skin.isHidden($0) && ["Knob", "Slider", "Button"].contains($0.type) && $0.rect.contains(point)
        }
    }

    private func playChanged(_ value: DragGesture.Value, play: PlayState) {
        let point = CGPoint(x: value.location.x / zoom, y: value.location.y / zoom)
        if playDrag == nil {
            let start = CGPoint(x: value.startLocation.x / zoom, y: value.startLocation.y / zoom)
            // Double-click on a control that opens an overlay (knob or menu).
            if (NSApp.currentEvent?.clickCount ?? 1) >= 2, let tab = skin.currentTab, let hit = skin.hitTest(start),
               let index = PlayState.parameterIndex(of: hit, in: tab.nodes),
               let kind = PlayState.overlayKind(of: hit, in: tab.nodes, tui: skin.tui) {
                play.overlay = PlayOverlay(kind: kind, parameter: index)
                playDrag = PlayDrag(node: hit, parameter: index, start: 0, inert: true)
                return
            }
            guard let node = playTarget(at: start),
                  let index = PlayState.parameterIndex(of: node, in: skin.currentTab?.nodes ?? []) else { return }
            let current = play.value(for: index, params: skin.params)
            playDrag = PlayDrag(node: node, parameter: index, start: current)
            if node.type == "Button" {
                let group = node.data["numButtonsInGroup"]?.intValue ?? 1
                let id = node.data["buttonId"]?.intValue ?? 0
                play.set(PlayState.pressed(buttonId: id, group: group, current: current), for: index)
                return
            }
            if node.type == "Slider" {
                play.set(PlayState.sliderValue(point: start, in: node.rect, vertical: node.data["direction"]?.stringValue == "Vertical"), for: index)
                return
            }
        }
        guard let drag = playDrag, !drag.inert else { return }
        switch drag.node.type {
        case "Knob":
            play.set(PlayState.dragged(from: drag.start, dy: value.translation.height / zoom,
                                       fine: NSEvent.modifierFlags.contains(.shift)), for: drag.parameter)
        case "Slider":
            play.set(PlayState.sliderValue(point: point, in: drag.node.rect, vertical: drag.node.data["direction"]?.stringValue == "Vertical"),
                     for: drag.parameter)
        default: break
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if let play { playChanged(value, play: play); return }
                focused = true
                let start = CGPoint(x: value.startLocation.x / zoom, y: value.startLocation.y / zoom)
                if dragMode == nil { begin(at: start) }
                let delta = CGSize(width: (value.translation.width / zoom).rounded(), height: (value.translation.height / zoom).rounded())
                switch dragMode {
                case .move(let applied):
                    skin.beginGesture()
                    let step = CGSize(width: delta.width - applied.width, height: delta.height - applied.height)
                    if step != .zero {
                        skin.move(ids: skin.selection, by: step)
                        dragMode = .move(applied: delta)
                    }
                case .resize(let handle, let original, let id):
                    skin.beginGesture()
                    skin.setRect(id: id, to: handle.resized(original, by: delta))
                case .marquee(let origin, let base):
                    let band = CGRect(x: min(origin.x, origin.x + delta.width), y: min(origin.y, origin.y + delta.height),
                                      width: abs(delta.width), height: abs(delta.height))
                    marquee = band
                    skin.selection = base.union(nodesInBand(band))
                case .frameMove(let moving, let all):
                    var frames = all
                    for i in moving where frames.indices.contains(i) { frames[i] = all[i].offsetBy(dx: delta.width, dy: delta.height) }
                    writeFrames(frames, delta: delta)
                case .frameGroupResize(let handle, let group, let outline, let all):
                    let target = handle.resized(outline, by: delta, minimum: 40)
                    var frames = all
                    for i in group where frames.indices.contains(i) { frames[i] = QLinks.stretched(all[i], from: outline, to: target) }
                    writeFrames(frames, delta: delta)
                case .frameMarquee(let origin, let base):
                    let band = CGRect(x: min(origin.x, origin.x + delta.width), y: min(origin.y, origin.y + delta.height),
                                      width: abs(delta.width), height: abs(delta.height))
                    marquee = band
                    let frames = skin.currentTab?.qlinkBounds ?? []
                    skin.frameSelection = base.union(frames.indices.filter { frames[$0].intersects(band) })
                case .frameResize(let handle, let index, let original, let all):
                    var frames = all
                    frames[index] = handle.resized(original, by: delta, minimum: 20)
                    writeFrames(frames, delta: delta)
                default: break
                }
            }
            .onEnded { _ in
                playDrag = nil
                // Dropped on another component's slots: it settles there and the other moves aside (Option: drop freely).
                if case .move(let applied) = dragMode, applied != .zero, !NSEvent.modifierFlags.contains(.option),
                   let message = skin.settleDrop(of: skin.selection, movedBy: applied) {
                    model.statusMessage = message
                }
                skin.endGesture()
                dragMode = nil
                marquee = nil
                if frameChanged {
                    frameChanged = false
                    // Fit the page's components to the new frames, as part of the same undo step.
                    if autoFit { model.fitPageToSlots() }
                    skin.collapseUndo(since: frameUndoMark)
                }
            }
    }

    /// Write the frames while they are dragged. Everything dragged since the mouse went down is one undo step.
    private func writeFrames(_ frames: [CGRect], delta: CGSize) {
        guard let tab = skin.currentTab, delta != .zero || frameChanged else { return }
        if !frameChanged { frameUndoMark = skin.undoMark; frameChanged = true }
        skin.beginGesture()
        skin.setQLinkFrames(frames, for: tab)
    }

    /// Mouse down in frame mode: a handle of the only selected frame; else the frame under the point (Shift or ⌘ adds
    /// it to the selection, and dragging moves every selected frame); on empty canvas a rubber band selects frames.
    private func beginFrame(at point: CGPoint) {
        let frames = skin.currentTab?.qlinkBounds ?? []
        let extend = NSEvent.modifierFlags.contains(.shift) || NSEvent.modifierFlags.contains(.command)
        let valid = skin.frameSelection.filter { frames.indices.contains($0) }
        if valid.count == 1, let i = valid.first,
           let handle = CanvasRenderer.handle(at: point, in: frames[i], zoom: zoom) {
            dragMode = .frameResize(handle, index: i, original: frames[i], all: frames)
            return
        }
        // Several selected areas: the handles of the outline around them stretch all of them together.
        let chosen = skin.frameSelection.filter { frames.indices.contains($0) }
        if chosen.count > 1 {
            let outline = chosen.dropFirst().reduce(frames[chosen.min() ?? 0]) { $0.union(frames[$1]) }
            if let handle = CanvasRenderer.handle(at: point, in: outline, zoom: zoom) {
                dragMode = .frameGroupResize(handle, group: Set(chosen), outline: outline, all: frames)
                return
            }
        }
        let hit = frames.indices.filter { frames[$0].contains(point) }.min { frames[$0].width * frames[$0].height < frames[$1].width * frames[$1].height }
        if let hit, !NSEvent.modifierFlags.contains(.option) {
            if extend {
                if skin.frameSelection.contains(hit) { skin.frameSelection.remove(hit) } else { skin.frameSelection.insert(hit) }
            } else if !skin.frameSelection.contains(hit) {
                skin.frameSelection = [hit]
            }
            dragMode = .frameMove(moving: skin.frameSelection, all: frames)
        } else {
            if !extend { skin.frameSelection = [] }
            dragMode = .frameMarquee(start: point, base: extend ? skin.frameSelection : [])
        }
    }

    private func begin(at point: CGPoint) {
        if editFrames { beginFrame(at: point); return }
        // Resize handle on the single selected node?
        if skin.selection.count == 1, let node = skin.selectedNodes.first, skin.canMove(node),
           let handle = CanvasRenderer.handle(at: point, in: node.rect, zoom: zoom) {
            dragMode = .resize(handle, original: node.rect, id: node.id)
            return
        }
        let extend = NSEvent.modifierFlags.contains(.shift) || NSEvent.modifierFlags.contains(.command)
        // A page-sized picture or panel behind everything is not worth grabbing: dragging on it (or with Option held,
        // anywhere) draws a rubber band instead. Such a backdrop can still be picked in the Layers list.
        let canvasArea = (skin.currentTab?.canvas.width ?? 1) * (skin.currentTab?.canvas.height ?? 1)
        let forceBand = NSEvent.modifierFlags.contains(.option)
        if !forceBand, let hit = skin.hitTest(point), hit.rect.width * hit.rect.height < canvasArea * 0.5 {
            if extend {
                if skin.selection.contains(hit.id) { skin.selection.remove(hit.id) } else { skin.selection.insert(hit.id) }
            } else if !skin.selection.contains(hit.id) {
                skin.selection = [hit.id]
            }
            dragMode = .move(applied: .zero)
        } else {
            // Empty canvas: drag a rubber band to select everything it covers (Shift or ⌘ adds to the selection).
            if !extend { skin.selection = [] }
            dragMode = .marquee(start: point, base: extend ? skin.selection : [])
        }
    }

    /// The components a rubber band covers: those with at least half of their area inside it, with their parts.
    private func nodesInBand(_ band: CGRect) -> Set<String> {
        guard band.width >= 2 || band.height >= 2 else { return [] }
        var ids = Set<String>()
        for node in skin.currentTab?.nodes ?? [] where node.depth == 0 && !skin.isHidden(node) && node.type != "Focus" {
            let area = node.rect.width * node.rect.height
            let overlap = node.rect.intersection(band)
            guard !overlap.isNull, area > 0, overlap.width * overlap.height >= area * 0.5 else { continue }
            ids.formUnion(skin.family(of: node.id))
        }
        return ids
    }

    // MARK: Keyboard

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let step: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
        if editFrames, play == nil { return nudgeFrame(press, step: step) }
        switch press.key {
        case .leftArrow: skin.move(ids: skin.selection, by: CGSize(width: -step, height: 0))
        case .rightArrow: skin.move(ids: skin.selection, by: CGSize(width: step, height: 0))
        case .upArrow: skin.move(ids: skin.selection, by: CGSize(width: 0, height: -step))
        case .downArrow: skin.move(ids: skin.selection, by: CGSize(width: 0, height: step))
        case .delete, .deleteForward: skin.delete(ids: skin.selection)
        case .escape: skin.selection = []
        default:
            if press.characters == "d", press.modifiers.contains(.command) { skin.duplicate(ids: skin.selection) }
            else if press.characters == "a", press.modifiers.contains(.command) {
                skin.selection = Set((skin.currentTab?.nodes ?? []).filter { $0.depth == 0 }.map(\.id))
            } else { return .ignored }
        }
        return .handled
    }

    /// Arrow keys move the selected focus frame (Shift = 10 px).
    private func nudgeFrame(_ press: KeyPress, step: CGFloat) -> KeyPress.Result {
        var d = CGSize.zero
        switch press.key {
        case .leftArrow: d.width = -step
        case .rightArrow: d.width = step
        case .upArrow: d.height = -step
        case .downArrow: d.height = step
        default: return .ignored
        }
        guard let tab = skin.currentTab, !skin.frameSelection.isEmpty else { return .handled }
        var frames = tab.qlinkBounds
        for i in skin.frameSelection where frames.indices.contains(i) { frames[i] = frames[i].offsetBy(dx: d.width, dy: d.height) }
        skin.setQLinkFrames(frames, for: tab)
        return .handled
    }

    // MARK: Drop from the library

    private func drop(ids: [String], at location: CGPoint) -> Bool {
        guard let id = ids.first, let item = ComponentLibrary.items.first(where: { $0.id == id }) else { return false }
        var options = LibraryOptions()
        options.origin = CGPoint(x: max(0, (location.x / zoom - 48).rounded()), y: max(0, (location.y / zoom - 48).rounded()))
        if item.bindsParameter { options.bindFreeParameters(for: item, in: skin) }
        if let p = options.parameter.flatMap({ skin.params.parameter(at: $0) }), p.isChoice, item.segments != nil {
            options.fullNames = p.choices
            if case .fits(let labels) = RadioLabelRule.evaluate(choices: p.choices).outcome { options.captions = labels }
        }
        model.insert(item, options: options)
        return true
    }
}
