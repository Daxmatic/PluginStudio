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
    @State private var renaming: SavedComponent?
    @State private var renameText = ""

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
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 10)], spacing: 10) {
                        ForEach(store.components) { component in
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

struct SavedComponentCard: View {
    let component: SavedComponent
    let store: ComponentStore
    let theme: Theme
    let action: () -> Void
    @State private var thumbnail: CGImage?

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: NSColor(
                        red: theme.page.r, green: theme.page.g, blue: theme.page.b, alpha: 1)))
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 2).resizable().interpolation(.high).scaledToFit().padding(10)
                    } else {
                        Image(systemName: "square.dashed").foregroundStyle(.secondary)
                    }
                }
                .frame(height: 96)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                VStack(spacing: 1) {
                    Text(component.name).font(.callout.weight(.medium)).lineLimit(1)
                    Text(component.source.isEmpty ? "\(Int(component.size.width)) × \(Int(component.size.height))"
                                                  : "from \(component.source)")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Insert “\(component.name)” into the skin. Right-click for rename and delete")
        .task(id: component) {
            thumbnail = store.cachedThumbnail(for: component)
            if thumbnail == nil { thumbnail = await store.loadThumbnail(for: component) }
        }
    }
}
