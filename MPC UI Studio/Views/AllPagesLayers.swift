//
//  AllPagesLayers.swift
//  MPC UI Studio
//
//  Layers → All pages: the components of every page, by page, so some can be picked on other pages and brought to
//  the page on the canvas (to try a layout on a fresh page, or to gather controls from several pages).
//

import SwiftUI

struct AllPagesLayers: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    /// "tab index|first node id" of the picked components.
    @State private var picked: Set<String> = []

    private struct Row: Identifiable {
        var id: String
        var tab: SkinTab
        var title: String
        var slot: String?
        var nodeIDs: [String]
    }

    private func rows(of tab: SkinTab) -> [Row] {
        skin.slotBlocks(on: tab)
            .sorted { ($0.area.rows.lowerBound, $0.area.columns.lowerBound) < ($1.area.rows.lowerBound, $1.area.columns.lowerBound) }
            .map { block in
                let name = block.parameter.flatMap { skin.params.parameter(at: $0)?.name } ?? block.nodes[0].name
                let link = QLinks.link(at: CGPoint(x: block.area.rect.midX, y: block.area.rect.midY))
                return Row(id: "\(tab.index)|\(block.nodes[0].id)", tab: tab, title: name,
                           slot: link.map { "Q\($0)" }, nodeIDs: block.nodes.map(\.id))
            }
    }

    var body: some View {
        let current = skin.currentTab
        let pages = skin.pageGroups.flatMap(\.pages)
        let all = pages.flatMap(rows(of:))
        let fromOthers = all.filter { picked.contains($0.id) && $0.tab.index != current?.index }
        VStack(alignment: .leading, spacing: 8) {
            List(selection: $picked) {
                ForEach(pages) { page in
                    Section {
                        ForEach(rows(of: page)) { row in
                            HStack {
                                Text(row.title).lineLimit(1)
                                Spacer()
                                if let slot = row.slot { Text(slot).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                            }
                            .tag(row.id)
                        }
                    } header: {
                        HStack {
                            Text("\(skin.keyLabel(of: page)) · \(page.name)")
                                .fontWeight(page.index == current?.index ? .bold : .regular)
                            Spacer()
                            if page.index != current?.index {
                                Button("Show") { skin.currentTabIndex = page.index }
                                    .buttonStyle(.borderless)
                                    .help("Show this page on the canvas")
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(minHeight: 200)

            Button {
                bring(fromOthers)
            } label: {
                Label(fromOthers.isEmpty ? "Bring to this page"
                      : "Bring \(fromOthers.count) to \(current.map { skin.keyLabel(of: $0) } ?? "this page")",
                      systemImage: "arrow.down.doc")
                    .frame(maxWidth: .infinity)
            }
            .disabled(fromOthers.isEmpty || !skin.isEditable)
            .help("Move the components picked on other pages to the free slots of the page on the canvas, with their Q-Links")
        }
        .onChange(of: skin.currentTabIndex) { picked = [] }
    }

    private func bring(_ rows: [Row]) {
        let groups = Dictionary(grouping: rows, by: { $0.tab.index }).map { (tab: $0.key, nodeIDs: $0.value.flatMap(\.nodeIDs)) }
        model.bringToCurrentPage(groups)
        picked = []
    }
}
