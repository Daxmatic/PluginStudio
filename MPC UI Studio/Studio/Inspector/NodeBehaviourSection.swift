//
//  NodeBehaviourSection.swift
//  MPC UI Studio
//
//  The Inspector's Behaviour box for one widget: when it is visible, focus, bounds type and "show only when".
//

import SwiftUI

struct NodeBehaviourSection: View {
    let skin: SkinDocument
    let node: SceneNode

    var body: some View {
        SectionBox("Behaviour") {
            behaviourPicker("Visible", key: "whenVisible", options: ["Always", "WhenFocussed", "WhenNotFocussed", "Never"],
                            fallback: node.whenVisible,
                            help: "When this widget is shown: always, only while it has focus, only while it does not, or never")
            behaviourPicker("Hardware focus", key: "acceptsHWFocus", options: ["Yes", "No", "Children"], fallback: "Yes",
                            help: "Whether the MPC hardware focus (the Q-Link knobs) can select this widget")
            behaviourPicker("If no data", key: "showWhenDataModelInvalid", options: ["Show", "Hide"], fallback: "Show",
                            help: "Whether the widget stays visible while its parameter has no data")
            behaviourPicker("Bounds type", key: "boundsType", options: ["Absolute", "Proportional", "Relative"], fallback: node.boundsKind,
                            help: "How the position is read: in pixels, as a share of the parent, or relative to it")
            ShowOnlyWhen(skin: skin, node: node)
        }
    }

    private func behaviourPicker(_ title: String, key: String, options: [String], fallback: String, help: String) -> some View {
        let current = node.boundsKindValue(key, in: skin) ?? fallback
        return Picker(title, selection: Binding(get: { current }, set: { skin.setBoundsField(key, $0, on: node) })) {
            ForEach(options + (options.contains(current) ? [] : [current]), id: \.self) { Text($0).tag($0) }
        }
        .help(help)
    }
}

private extension SceneNode {
    /// Reads a string field from this node's `bounds` object.
    func boundsKindValue(_ key: String, in skin: SkinDocument) -> String? {
        skin.tui.value(at: path + [.key("bounds"), .key(key)])?.stringValue
    }
}
