//
//  HelpView.swift
//  MPC UI Studio
//
//  The Help window: a topic list on the left, the selected page on the right.
//

import SwiftUI

struct HelpView: View {
    static let windowID = "help"

    @State private var selection: HelpTopic
    @State private var search = ""

    init(initialTopic: HelpTopic? = nil) {
        _selection = State(initialValue: initialTopic ?? HelpTopic.overview)
    }

    private var topics: [HelpTopic] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return HelpTopic.all }
        return HelpTopic.all.filter { topic in
            topic.title.localizedCaseInsensitiveContains(q) || topic.blocks.contains { $0.plainText.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(topics, selection: $selection) { topic in
                Label(topic.title, systemImage: topic.symbol).tag(topic)
            }
            .navigationSplitViewColumnWidth(min: 250, ideal: 270, max: 320)
            .searchable(text: $search, placement: .sidebar, prompt: "Search help")
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label(selection.title, systemImage: selection.symbol)
                        .font(.largeTitle.bold())
                        .padding(.bottom, 4)
                    ForEach(Array(selection.blocks.enumerated()), id: \.offset) { _, block in
                        BlockView(block: block)
                    }
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .textSelection(.enabled)
        }
        .navigationTitle("Plugin Studio Help")
        .frame(minWidth: 760, minHeight: 520)
    }
}

private extension HelpBlock {
    var plainText: String {
        switch self {
        case .heading(let t), .text(let t), .tip(let t), .warning(let t): t
        case .steps(let items), .bullets(let items): items.joined(separator: " ")
        }
    }
}

private struct BlockView: View {
    let block: HelpBlock

    var body: some View {
        switch block {
        case .heading(let title):
            Text(title).font(.title2.bold()).padding(.top, 10)
        case .text(let text):
            Text(text).font(.body)
        case .steps(let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)")
                            .font(.callout.bold().monospacedDigit()).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(Circle().fill(.tint))
                        Text(item)
                    }
                }
            }
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary)
                        Text(item)
                    }
                }
            }
        case .tip(let text):
            callout(text, symbol: "lightbulb", colour: .blue)
        case .warning(let text):
            callout(text, symbol: "exclamationmark.triangle", colour: .orange)
        }
    }

    private func callout(_ text: String, symbol: String, colour: Color) -> some View {
        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(colour) }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colour.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

#Preview("Help — Tutorial", traits: .fixedLayout(width: 960, height: 700)) {
    HelpView(initialTopic: .tutorial)
}

#Preview("Help — Your MPC", traits: .fixedLayout(width: 960, height: 1100)) {
    HelpView(initialTopic: .mpc)
}
