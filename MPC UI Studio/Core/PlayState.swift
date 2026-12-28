//
//  PlayState.swift
//  MPC UI Studio
//
//  Play mode: live parameter values so knobs, sliders, buttons and labels can
//  be tried out on the canvas.  Values are normalised 0…1 per parameter index,
//  so widgets bound to the same parameter always move together.  No sound and
//  no MPC drag feel: this only shows how the artwork behaves.
//

import CoreGraphics
import Foundation
import Observation

@Observable
final class PlayState {
    /// Normalised values by parameter index. Missing = the parameter's default.
    private(set) var values: [Int: Double] = [:]
    /// Bumped on every change so the canvas redraws.
    private(set) var revision = 0
    /// The overlay currently open (after a double-click on a control that opens one).
    var overlay: PlayOverlay?

    func value(for index: Int, params: ParameterTable) -> Double {
        values[index] ?? Self.defaultValue(for: params.parameter(at: index))
    }

    func set(_ value: Double, for index: Int) {
        values[index] = min(1, max(0, value))
        revision += 1
    }

    func reset() {
        overlay = nil
        values.removeAll()
        revision += 1
    }

    // MARK: Pure helpers

    nonisolated static let fallbackValue = 0.5

    nonisolated static func defaultValue(for parameter: PluginParameter?) -> Double {
        guard let parameter else { return fallbackValue }
        if let n = parameter.defaultNormalised { return min(1, max(0, n)) }
        if let d = parameter.defaultValue, let lo = parameter.minValue, let hi = parameter.maxValue, hi > lo {
            return min(1, max(0, (d - lo) / (hi - lo)))
        }
        return parameter.isChoice || parameter.kind == .bool ? 0 : fallbackValue
    }

    /// Film-strip frame for a normalised value.
    nonisolated static func frameIndex(value: Double, frames: Int) -> Int {
        guard frames > 1 else { return 0 }
        let v = min(1, max(0, value))
        return min(frames - 1, Int((v * Double(frames - 1)).rounded()))
    }

    /// New value after dragging a knob: up increases. `fine` slows it down.
    nonisolated static func dragged(from start: Double, dy: CGFloat, fine: Bool = false) -> Double {
        let pixelsForFullRange: Double = fine ? 800 : 200
        return min(1, max(0, start - Double(dy) / pixelsForFullRange))
    }

    /// Slider position (0…1) for a point along its track.
    nonisolated static func sliderValue(point: CGPoint, in rect: CGRect, vertical: Bool) -> Double {
        guard rect.width > 0, rect.height > 0 else { return 0 }
        let t = vertical ? (rect.maxY - point.y) / rect.height : (point.x - rect.minX) / rect.width
        return min(1, max(0, Double(t)))
    }

    /// Which segment of a radio group is selected.
    nonisolated static func selectedSegment(value: Double, group: Int) -> Int {
        guard group > 1 else { return value >= 0.5 ? 1 : 0 }
        return min(group - 1, max(0, Int((value * Double(group - 1)).rounded())))
    }

    /// Value after pressing a button. Radio segments pick their own slot; toggles flip.
    nonisolated static func pressed(buttonId: Int, group: Int, current: Double) -> Double {
        group > 1 ? Double(min(group - 1, max(0, buttonId))) / Double(group - 1) : (current >= 0.5 ? 0 : 1)
    }

    /// Text a Value label shows: choice name, otherwise number plus unit.
    nonisolated static func displayText(value: Double, parameter: PluginParameter?) -> String {
        guard let parameter else { return String(format: "%.2f", value) }
        if parameter.isChoice, !parameter.choices.isEmpty {
            let i = min(parameter.choices.count - 1, max(0, Int((value * Double(parameter.choices.count - 1)).rounded())))
            return parameter.choices[i]
        }
        if parameter.kind == .bool { return value >= 0.5 ? "On" : "Off" }
        var shown = value
        if let lo = parameter.minValue, let hi = parameter.maxValue, hi > lo { shown = lo + value * (hi - lo) }
        let number: String
        if parameter.kind == .int || abs(shown) >= 100 { number = String(Int(shown.rounded())) }
        else { number = String(format: "%.2f", shown) }
        return parameter.unit.isEmpty ? number : "\(number) \(parameter.unit)"
    }

    /// The parameter a widget controls. Widgets inside a shared component carry
    /// no handle of their own, so the nearest container above supplies it.
    nonisolated static func parameterIndex(of node: SceneNode, in nodes: [SceneNode]) -> Int? {
        if let handle = node.handle, let i = ParameterTable.parameterIndex(of: handle) { return i }
        var id = node.id
        while let slash = id.lastIndex(of: "/") {
            id = String(id[..<slash])
            if let parent = nodes.first(where: { $0.id == id }),
               let handle = parent.handle, let i = ParameterTable.parameterIndex(of: handle) { return i }
        }
        return nil
    }

    /// Which overlay a double-click on `node` opens, if any. The control's shared definition
    /// carries a "Show Overlay" action naming the overlay definition; its widget type says
    /// whether it is a knob or a menu overlay. Imported overlays are judged by their name.
    nonisolated static func overlayKind(of node: SceneNode, in nodes: [SceneNode], tui: JSON) -> PlayOverlay.Kind? {
        guard let pageData = tui["pageData"] else { return nil }
        let definitions = SkinScene.localDefinitions(pageData)
        var candidates: [SceneNode] = []
        var id = node.id
        if node.isContainer { candidates.append(node) }
        while let slash = id.lastIndex(of: "/") {
            id = String(id[..<slash])
            if let parent = nodes.first(where: { $0.id == id }), parent.isContainer { candidates.append(parent) }
        }
        for container in candidates {
            let actions = definitions[container.type]?.value["actions"]?.arrayValue ?? []
            for action in actions where action["handler"]?.stringValue == "Show Overlay"
                && action["onAction"]?.stringValue == "Double Click" {
                let key = action["additionalData"]?.stringValue ?? ""
                if let overlayDef = definitions[key]?.value {
                    let types = (overlayDef["componentsData"]?.arrayValue ?? []).compactMap { $0["componentData"]?["type"]?.stringValue }
                    if types.contains("MenuOverlay") { return .menu }
                    if types.contains("KnobOverlay") { return .knob }
                }
                return key.lowercased().contains("menu") ? .menu : .knob
            }
        }
        return nil
    }
}

/// An overlay shown in Play mode, bound to one parameter.
struct PlayOverlay: Equatable {
    enum Kind { case knob, menu }
    let kind: Kind
    let parameter: Int
}
