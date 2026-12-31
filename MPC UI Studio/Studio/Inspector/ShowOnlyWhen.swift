//
//  ShowOnlyWhen.swift
//  MPC UI Studio
//
//  Show a widget only while a choice parameter has one value (an IndexedEnabling handle).
//

import SwiftUI

/// Builds the IndexedEnabling handle that shows a widget only for one choice of a parameter.
struct ShowOnlyWhen: View {
    let skin: SkinDocument
    let node: SceneNode
    @State private var parameter = 0
    @State private var choice = 0
    @State private var open = false

    var body: some View {
        let choices = skin.params.parameters.filter { $0.isChoice || $0.kind == .bool }
        DisclosureGroup("Show only when…", isExpanded: $open) {
            VStack(alignment: .leading, spacing: 6) {
                if choices.isEmpty {
                    Text("This plugin has no choice parameters.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Picker("Parameter", selection: $parameter) {
                        ForEach(choices) { p in Text("\(p.index) · \(p.name)").tag(p.index) }
                    }
                    let info = skin.params.parameter(at: parameter)
                    let count = max(info?.choices.count ?? 2, 2)
                    Picker("equals", selection: $choice) {
                        ForEach(0..<count, id: \.self) { i in
                            Text(info?.choices.indices.contains(i) == true ? info?.choices[i] ?? "\(i)" : "\(i)").tag(i)
                        }
                    }
                    HStack {
                        Button("Apply") { skin.showOnly(node, whenParameter: parameter, equals: choice, of: count) }
                        Button("Clear") { skin.clearShowOnly(node) }
                    }
                    .controlSize(.small)
                    Text("Writes bounds version 2 with an IndexedEnabling handle in additionalInvalidatingHandles.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            if let c = skin.showOnlyCondition(of: node) { parameter = c.parameter; choice = c.choice; open = true }
            else if let first = skin.params.parameters.first(where: { $0.isChoice || $0.kind == .bool }) { parameter = first.index }
        }
    }
}
