//
//  MyComponentsView.swift
//  MPC UI Studio
//
//  Reusable widgets you saved: styled in one skin, used in all of them.
//  Also the way to import widgets from existing plugins: open that plugin,
//  select the widgets you like, save them here, then reopen your own skin.
//

import SwiftUI

struct MyComponentsView: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument

    @State private var naming = false
    @State private var newName = ""
    /// The one group that is open; the others are folded to a heading. Nil until you open one.
    @State private var openKind: String?
    /// Rows (names) or cards (pictures).
    @AppStorage("myComponentsAsList") private var asList = true
    @State private var query = ""
    /// Sub-groups (a style or plugin's name) opened inside a long group.
    @State private var openSubgroups: Set<String> = []
    @State private var renaming: SavedComponent?
    @State private var renameText = ""

    private var store: ComponentStore { model.components }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var selectionCount: Int { skin.selectedNodes.count }

    /// The open group: the one you chose, else the first. An empty choice means everything is folded.
    /// The groups to show: everything, or only the components whose name contains the search text.
    private var groups: [(kind: String, items: [SavedComponent])] {
        guard searching else { return store.groupedByKind }
        let text = query.trimmingCharacters(in: .whitespaces)
        return store.groupedByKind.compactMap { group in
            let hits = group.items.filter { $0.name.localizedCaseInsensitiveContains(text) || $0.source.localizedCaseInsensitiveContains(text) }
            return hits.isEmpty ? nil : (group.kind, hits)
        }
    }

    private var openKindResolved: String? {
        if let openKind { return openKind.isEmpty ? nil : openKind }
        return store.groupedByKind.first?.kind
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                saveBox

                if store.components.isEmpty {
                    ContentUnavailableView(
                        "Nothing saved yet",
                        systemImage: "square.stack.3d.up",
                        description: Text("Select widgets on the canvas and save them. Open any finished plugin to lift its widgets into your own library."))
                        .frame(maxWidth: .infinity)
                } else {
                    TextField("Search names", text: $query).textFieldStyle(.roundedBorder)
                    ForEach(groups, id: \.kind) { group in
                        let isOpen = searching || openKindResolved == group.kind
                        FoldHeader(title: group.kind, count: group.items.count, isOpen: isOpen) {
                            withAnimation(.easeInOut(duration: 0.15)) { openKind = isOpen ? "" : group.kind }
                        }
                        if isOpen { groupBody(group.items, kind: group.kind) }
                    }
                }
            }
            .padding(14)
        }
        .alert("Save as component", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { model.saveSelectionAsComponent(named: name) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves \(selectionCount) widget\(selectionCount == 1 ? "" : "s") with their artwork. Parameters are rebound when you use it.")
        }
        .alert("Rename component", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let renaming, !renameText.trimmingCharacters(in: .whitespaces).isEmpty {
                    store.rename(renaming, to: renameText.trimmingCharacters(in: .whitespaces))
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    /// A long group is split by the name before " - " (a style or plugin), each folded on its own.
    private static let splitFrom = 12

    private func prefix(of component: SavedComponent) -> String {
        component.name.components(separatedBy: " - ").dropLast().first ?? "Other"
    }

    @ViewBuilder
    private func groupBody(_ items: [SavedComponent], kind: String) -> some View {
        let byPrefix = Dictionary(grouping: items, by: prefix(of:))
        if !searching, items.count > Self.splitFrom, byPrefix.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(byPrefix.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { name in
                    let key = "\(kind)/\(name)"
                    let isOpen = openSubgroups.contains(key)
                    FoldHeader(title: name, count: byPrefix[name]?.count ?? 0, isOpen: isOpen, closesOthers: false) {
                        if isOpen { openSubgroups.remove(key) } else { openSubgroups.insert(key) }
                    }
                    .padding(.leading, 12)
                    if isOpen { rows(byPrefix[name] ?? []) }
                }
            }
        } else {
            rows(items)
        }
    }

    @ViewBuilder
    private func rows(_ items: [SavedComponent]) -> some View {
        if asList {
            VStack(spacing: 4) {
                ForEach(items) { component in
                    SavedComponentRow(component: component, store: store, theme: model.theme) { model.insert(component) }
                        .disabled(!skin.isEditable)
                        .contextMenu { menu(for: component) }
                }
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 10)], spacing: 10) {
                ForEach(items) { component in
                    SavedComponentCard(component: component, store: store, theme: model.theme) { model.insert(component) }
                        .disabled(!skin.isEditable)
                        .contextMenu { menu(for: component) }
                }
            }
        }
    }

    @ViewBuilder
    private func menu(for component: SavedComponent) -> some View {
        Button("Rename…") { renaming = component; renameText = component.name }
        Divider()
        Button("Delete", role: .destructive) { store.delete(component) }
    }

    private var saveBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("My Components").font(.headline)
                Spacer()
                Picker("Show as", selection: $asList) {
                    Image(systemName: "list.bullet").tag(true).help("A list of names")
                    Image(systemName: "square.grid.2x2").tag(false).help("Cards with pictures")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Button {
                newName = skin.selectedNodes.count == 1 ? (skin.selectedNodes.first?.name ?? "") : ""
                naming = true
            } label: {
                Label(selectionCount == 0 ? "Select widgets to save" : "Save selection (\(selectionCount))",
                      systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectionCount == 0)
                .help("Save the selected widgets so you can reuse them in any skin")
            if !skin.isEditable {
                Label("This skin is read-only. You can still save its widgets here.", systemImage: "lock")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
