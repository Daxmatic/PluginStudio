//
//  InspectorView.swift
//  MPC UI Studio
//
//  The widget inspector.  It edits only keys that already exist on a widget,
//  so the MPC's per-version key requirements can never be broken from here;
//  changing a widget's kind is done with "Swap component", which regenerates
//  it properly.
//

import SwiftUI

// MARK: - Skin helpers used by the inspector

extension SkinDocument {
    /// Write a value inside a widget's `data` at a nested path (for example textStyle → font → height).
    func setData(at sub: JSONPath, _ value: JSON, on node: SceneNode) {
        edit { $0.setValue(value, at: node.path + [.key("componentData"), .key("data")] + sub) }
    }
}

struct InspectorView: View {
    let skin: SkinDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let nodes = skin.selectedNodes
                switch nodes.count {
                case 0: TabInspector(skin: skin)
                case 1: NodeInspector(skin: skin, node: nodes[0])
                default: MultiInspector(skin: skin, nodes: nodes)
                }
            }
            .padding(14)
        }
    }
}
