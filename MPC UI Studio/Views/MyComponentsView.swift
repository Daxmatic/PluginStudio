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
    @State private var renaming: SavedComponent?
    @State private var renameText = ""

    private var store: ComponentStore { model.components }
    private var selectionCount: Int { skin.selectedNodes.count }

    /// The saved components under their kind, kinds in a fixed order, names in the store's order.
    private var groups: [(kind: String, items: [SavedComponent])] {
        let order = ["Knobs", "Sliders & faders", "Buttons", "Overlays", "Displays", "Text", "Pictures", "Groups", "Other"]
        let byKind = Dictionary(grouping: store.components, by: \.kind)
        return order.compactMap { kind in byKind[kind].map { (kind, $0) } }
            + byKind.keys.filter { !order.contains($0) }.sorted().map { ($0, byKind[$0] ?? []) }
    }

    /// The open group: the one you chose, else the first. An empty choice means everything is folded.
    private var openKindResolved: String? {
        if let openKind { return openKind.isEmpty ? nil : openKind }
        return groups.first?.kind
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
                    ForEach(groups, id: \.kind) { group in
                        let isOpen = openKindResolved == group.kind
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { openKind = isOpen ? "" : group.kind }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                    .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                                Text("\(group.kind) · \(group.items.count)").font(.callout.weight(.semibold))
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(isOpen ? "Fold \(group.kind)" : "Show \(group.kind); the other groups fold")
                        if isOpen {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 10)], spacing: 10) {
                            ForEach(group.items) { component in
                                SavedComponentCard(component: component, store: store, theme: model.theme) { model.insert(component) }
                                    .disabled(!skin.isEditable)
                                    .contextMenu {
                                        Button("Rename…") { renaming = component; renameText = component.name }
                                        Divider()
                                        Button("Delete", role: .destructive) { store.delete(component) }
                                    }
                            }
                        }
                        }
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

    private var saveBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("My Components").font(.headline)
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
