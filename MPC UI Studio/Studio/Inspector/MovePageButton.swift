//
//  MovePageButton.swift
//  MPC UI Studio
//
//  "Move to page…" for the selected components: pick the page and where on it they land (the first free
//  slots, a slot of your choice, or the same place). Their Q-Link knobs move with them.
//

import SwiftUI

struct MovePageButton: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let nodes: [SceneNode]
    @State private var showing = false
    @State private var pageIndex: Int?
    @State private var placement: Choice = .firstFree
    /// Row * 4 + column of the chosen slot.
    @State private var slot = 0
    @AppStorage("moveAside") private var moveAside = true

    private enum Choice: Hashable { case firstFree, slot, twins, samePlace }

    private var pages: [SkinTab] { skin.pagesToMoveTo() }
    private var count: Int { skin.componentTops(of: nodes).filter { !$0.isGroupOutline }.count }
    private var destination: SkinTab? { pages.first { $0.index == pageIndex } ?? pages.first }

    var body: some View {
        Button { showing = true } label: {
            Label(count > 1 ? "Move \(count) components to page…" : "Move to page…", systemImage: "arrow.right.doc.on.clipboard")
        }
        .buttonStyle(.bordered)
        .disabled(pages.isEmpty || count == 0 || !skin.isEditable)
        .help(pages.isEmpty ? "The skin has no other page. Add a page or sub-page first"
              : "Move the selected components, with their Q-Link knobs, to another page")
        .popover(isPresented: $showing, arrowEdge: .leading) { popover }
    }

    private var popover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Move to page").font(.headline)
            Picker("Page", selection: Binding(get: { destination?.index ?? 0 }, set: { pageIndex = $0 })) {
                ForEach(pages) { page in Text("\(skin.keyLabel(of: page)) · \(page.name)").tag(page.index) }
            }
            if skin.file == .touch {
                Picker("Place", selection: $placement) {
                    Text("First free slots").tag(Choice.firstFree)
                    Text("A slot…").tag(Choice.slot)
                    Text("Twin slots").tag(Choice.twins)
                    Text("Same place").tag(Choice.samePlace)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if placement == .slot { slotGrid }
                Toggle("Move what's in the way aside", isOn: $moveAside)
                    .toggleStyle(.checkbox)
                    .help("Components already on those slots move to the first free slots of that page, with their Q-Links, instead of ending up underneath")
                Text(explanation).font(.caption).foregroundStyle(.secondary).frame(width: 300, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { showing = false }
                Button("Move", action: move).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(destination == nil)
            }
        }
        .padding(14)
    }

    private var explanation: String {
        switch placement {
        case .firstFree: "Each component goes to the first free slots on that page, in reading order. Their Q-Link knobs follow."
        case .slot: "The top-left of the selection goes on the slot you pick; the others keep their distances. Numbers are the Q-Links."
        case .twins: "Each component goes in the slot its twin has (Osc B Pitch where Osc A Pitch is: names that differ by one letter or number). Those without a twin go to the first free slots."
        case .samePlace: "Every component keeps its position. Their Q-Link knobs follow."
        }
    }

    /// The 4 x 4 slots as the knobs sit on the MPC (Q-Link 13..16 on top). Slots with something on them are dimmed.
    private var slotGrid: some View {
        let used = destination.map { PageMove.occupiedSlots(skin.occupiedRects(on: $0)) } ?? []
        return Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(0..<PageMove.rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<PageMove.columns, id: \.self) { column in
                        let index = row * PageMove.columns + column
                        Button { slot = index } label: {
                            Text("\(QLinks.physicalRows[row][column])").monospacedDigit().frame(width: 44, height: 24)
                        }
                        .buttonStyle(.bordered)
                        .tint(slot == index ? .accentColor : nil)
                        .opacity(used.contains(index) ? 0.45 : 1)
                        .help(used.contains(index) ? "Something is already on this slot" : "Free")
                    }
                }
            }
        }
    }

    private func move() {
        guard let page = destination else { return }
        let chosen: PageMove.Placement = switch placement {
        case .firstFree: .firstFreeSlots
        case .samePlace: .samePlace
        case .twins: .twinSlots
        case .slot: .slot(row: slot / PageMove.columns, column: slot % PageMove.columns)
        }
        model.moveToPage(nodes, page: page, placement: skin.file == .touch ? chosen : .samePlace, moveAside: moveAside)
        showing = false
    }
}
