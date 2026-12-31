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
    /// Rows (names) or cards (pictures).
    @AppStorage("myComponentsAsList") private var asList = true
    /// The chosen kind and style and the search; nothing chosen means the list is folded away.
    @State private var filter = ComponentFilter()
    @State private var renaming: SavedComponent?
    @State private var renameText = ""
    @State private var browsing = false

    private var store: ComponentStore { model.components }
    private var selectionCount: Int { skin.selectedNodes.count }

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
                    Button {
                        browsing = true
                    } label: {
                        Label("Browse All Components…", systemImage: "square.grid.3x3")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .help("Open My Components in a large window, with big pictures to choose from")
                    TextField("Search names", text: $filter.query).textFieldStyle(.roundedBorder)
                    filters
                    results
                }
            }
            .padding(14)
        }
        .sheet(isPresented: $browsing) {
            ComponentBrowser(skin: skin, filter: $filter)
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

    /// The kind and style chips; each count follows the other choice and the search.
    private var filters: some View {
        let groups = store.groupedByKind
        return VStack(alignment: .leading, spacing: 8) {
            Text("Kind").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ToggleChips(options: filter.kinds(in: groups), selection: $filter.kind)
            Text("Style").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ToggleChips(options: filter.styles(in: groups), selection: $filter.style)
        }
    }

    /// The matching components, under a plain heading per style (or kind). Nothing until something is chosen.
    @ViewBuilder
    private var results: some View {
        let sections = filter.sections(in: store.groupedByKind)
        if !filter.isActive {
            Text("Choose a kind or a style, or search.").font(.callout).foregroundStyle(.secondary)
        } else if sections.isEmpty {
            Text("Nothing matches.").font(.callout).foregroundStyle(.secondary)
        } else {
            ForEach(sections, id: \.heading) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(section.heading) · \(section.items.count)").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    rows(section.items)
                }
            }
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
