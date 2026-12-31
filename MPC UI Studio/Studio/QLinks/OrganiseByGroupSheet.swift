//
//  OrganiseByGroupSheet.swift
//  MPC UI Studio
//
//  Organise by group: review the groups suggested from the parameter names, move components between them, rename
//  and reorder them, then lay the page out with each group on its own rows (or columns) and Q-Link area.
//

import SwiftUI

struct OrganiseByGroupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let skin: SkinDocument
    @State private var items: [OrganiseItem]
    @State private var order: [String]
    @State private var rows: Bool
    @AppStorage("organiseTwins") private var twins: PageOrganiser.TwinMode = .nextPage

    init(skin: SkinDocument, rows: Bool) {
        self.skin = skin
        let items = skin.organiseItems()
        _items = State(initialValue: items)
        var order: [String] = []
        for item in items where !order.contains(item.group) { order.append(item.group) }
        // "Other" goes last.
        if let i = order.firstIndex(of: PageOrganiser.otherName) { order.append(order.remove(at: i)) }
        _order = State(initialValue: order)
        _rows = State(initialValue: rows)
    }

    private var usedOrder: [String] { order.filter { name in items.contains { $0.group == name } } }
    private var plan: PageOrganiser.Plan { skin.organisePlan(items, groupOrder: usedOrder, rows: rows, twins: twins) }
    private var hasTwins: Bool { !PageOrganiser.twinGroups(usedOrder).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Organise by group").font(.headline)
            Text("Each group gets its own \(rows ? "rows" : "columns") and Q-Link area. Groups that don't fit go on the next sub-pages.")
                .font(.callout).foregroundStyle(.secondary)

            Picker("Groups run in", selection: $rows) {
                Text("Columns").tag(false)
                Text("Rows").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()

            if hasTwins {
                Picker("Twin groups (A and B)", selection: $twins) {
                    ForEach(PageOrganiser.TwinMode.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
                .help("Groups whose names differ by one letter or number, such as Osc A and Osc B: each control goes in the same slot as its twin")
            }

            List {
                ForEach(order, id: \.self) { group in
                    Section {
                        ForEach(items.filter { $0.group == group }) { item in
                            itemRow(item)
                        }
                    } header: {
                        groupHeader(group)
                    }
                }
            }
            .frame(minHeight: 320)

            HStack {
                Button("New Group", systemImage: "plus", action: addGroup)
                Spacer()
                Text(summary).font(.callout).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Organise", action: apply)
                    .keyboardShortcut(.defaultAction)
                    .disabled(items.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 600)
    }

    private func itemRow(_ item: OrganiseItem) -> some View {
        HStack {
            Text(item.name).lineLimit(1)
            if !item.area.isSingle {
                Text(item.area.sizeText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Group", selection: groupBinding(of: item.id)) {
                ForEach(order, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private func groupHeader(_ group: String) -> some View {
        let index = order.firstIndex(of: group) ?? 0
        let count = items.filter { $0.group == group }.count
        return HStack(spacing: 8) {
            TextField("Group name", text: nameBinding(of: group))
                .textFieldStyle(.plain)
                .font(.headline)
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Button("Move Up", systemImage: "chevron.up") { order.swapAt(index, index - 1) }
                .disabled(index == 0)
            Button("Move Down", systemImage: "chevron.down") { order.swapAt(index, index + 1) }
                .disabled(index == order.count - 1)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    /// "4 groups on F1 and 1 new sub-page"
    private var summary: String {
        let used = order.filter { name in items.contains { $0.group == name } }.count
        let pages = plan.pageCount
        return "\(used) group\(used == 1 ? "" : "s") on \(pages) page\(pages == 1 ? "" : "s")"
    }

    private func groupBinding(of id: String) -> Binding<String> {
        Binding(
            get: { items.first { $0.id == id }?.group ?? "" },
            set: { group in
                guard let i = items.firstIndex(where: { $0.id == id }) else { return }
                items[i].group = group
            })
    }

    /// Renaming a group renames it on its components; a name another group has merges the two.
    private func nameBinding(of group: String) -> Binding<String> {
        Binding(
            get: { group },
            set: { name in
                let name = name.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, name != group else { return }
                for i in items.indices where items[i].group == group { items[i].group = name }
                if order.contains(name) { order.removeAll { $0 == group } }
                else if let i = order.firstIndex(of: group) { order[i] = name }
            })
    }

    private func addGroup() {
        var n = order.count + 1
        while order.contains("Group \(n)") { n += 1 }
        order.append("Group \(n)")
    }

    private func apply() {
        model.organise(items, groupOrder: usedOrder, rows: rows, twins: twins)
        dismiss()
    }
}
