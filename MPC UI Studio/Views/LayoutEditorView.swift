//
//  LayoutEditorView.swift
//  MPC UI Studio
//
//  Editor for ui.json: the SDK's 4 × 4 control grid per page.  Slots sit at
//  the MPC's real positions, so what you see is the generated layout.
//

import AppKit
import SwiftUI

struct LayoutEditorView: View {
    @Environment(AppModel.self) private var model
    let layout: LayoutDocument

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 250)
                .background(.background.secondary.opacity(0.5))
            Divider()
            VStack(spacing: 0) {
                LayoutGrid(layout: layout)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .underPageBackgroundColor))
                HStack {
                    if let page = layout.page { Text("\(page.name) — 4 × 4 slots · \(layout.qlinkGroupsByRow ? "Q-Link groups are rows" : "Q-Link groups are columns")").foregroundStyle(.secondary) }
                    Spacer()
                    if layout.isDirty { Label("Unsaved", systemImage: "circle.fill").foregroundStyle(.orange) }
                }
                .font(.caption)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.bar)
            }
            // The shared colour panel slides in beside the inspector, as in the skin editor.
            .overlay(alignment: .trailing) {
                if let edit = model.colourEdit {
                    ColourSidePanel(edit: edit).transition(.move(edge: .trailing))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.colourEdit?.id)
            Divider()
            LayoutInspector(layout: layout)
                .frame(width: 340)
                .background(.background.secondary.opacity(0.5))
        }
        .onDisappear { model.colourEdit = nil }
        .toolbar {
            ToolbarItemGroup {
                Button { try? layout.save(); model.statusMessage = "Saved ui.json" } label: { Label("Save ui.json", systemImage: "square.and.arrow.down") }
                    .help("Save ui.json")
                    .disabled(!layout.isDirty)
                Button { layout.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.disabled(!layout.canUndo)
                    .help("Undo the last change (⌘Z)")
                Button { layout.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }.disabled(!layout.canRedo)
                    .help("Redo the change you undid (⇧⌘Z)")
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Pages").font(.headline)
                        Spacer()
                        Button { layout.addPage(named: "Page \(layout.pages.count + 1)") } label: { Image(systemName: "plus") }
                            .buttonStyle(.borderless).disabled(layout.pages.count >= 32)
                                .help("Add a page (up to 32)")
                    }
                    ForEach(layout.pages) { page in pageRow(page) }
                }

                Divider()
                stylePanel
                Divider()
                problems
            }
            .padding(12)
        }
    }

    private func pageRow(_ page: LayoutPage) -> some View {
        let selected = page.index == layout.currentPage
        return HStack(spacing: 8) {
            Text("F\(page.index + 1)").font(.system(.caption2, design: .monospaced).weight(.bold))
                .padding(.horizontal, 5).padding(.vertical, 2).background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            Text(page.name).lineLimit(1)
            Spacer()
            Text("\(page.controls.filter { $0.widget != .empty }.count)/16").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(selected ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onTapGesture { layout.currentPage = page.index; layout.selectedSlot = nil }
            .help("Show this page. Right-click to move or delete it")
        .contextMenu {
            Button("Move up") { layout.movePage(page.index, by: -1) }.disabled(page.index == 0)
            Button("Move down") { layout.movePage(page.index, by: 1) }.disabled(page.index == layout.pages.count - 1)
            Divider()
            Button("Delete page", role: .destructive) { layout.removePage(page.index) }.disabled(layout.pages.count <= 1)
        }
    }

    private var stylePanel: some View {
        let style = layout.style
        return VStack(alignment: .leading, spacing: 8) {
            Text("Style").font(.headline)
            colour("Background", style.background, key: "background")
            colour("Accent", style.accent, key: "accent")
            ThemeColourPicker(title: "Text", hex: style.text, background: rgba(style.background), theme: model.theme) {
                layout.setStyle("text", hex: $0)
            }
            ThemeColourPicker(title: "Names", hex: style.muted, background: rgba(style.background), theme: model.theme) {
                layout.setStyle("muted", hex: $0)
            }
            Picker("Q-Link groups", selection: Binding(get: { layout.qlinkGroupsByRow }, set: { layout.setQLinkGroups(rows: $0) })) {
                Text("Columns").tag(false); Text("Rows").tag(true)
            }
            .pickerStyle(.segmented)
                    .help("Group the Q-Links by column or by row")
            LabeledContent("Kit") { Text(layout.kitDescription).foregroundStyle(.secondary) }
                .font(.callout)
            let ratio = RGBA.contrast(rgba(style.muted), rgba(style.background))
            if ratio < 4.5 {
                Label(String(format: "Names have %.1f:1 contrast; text needs 4.5:1.", ratio), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func colour(_ title: String, _ hex: String, key: String) -> some View {
        ColourField(id: "layout.\(key)", title: title, supportsOpacity: false,
                    read: { rgba(hex) }, write: { layout.setStyle(key, hex: $0.argbString) })
    }

    private func rgba(_ hex: String) -> RGBA {
        guard hex.count == 8, let v = UInt32(hex, radix: 16) else { return RGBA(0x000000) }
        return RGBA(v & 0xFFFFFF)
    }

    private var problems: some View {
        let list = layout.radioProblems()
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Radio buttons").font(.headline)
                Spacer()
                if list.isEmpty { Label("All clear", systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(.green) }
            }
            if layout.params.isEmpty {
                Text("No params.json found, so choice labels cannot be checked. Build the plugin first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(list) { problem in
                Button {
                    layout.currentPage = problem.page
                    layout.selectedSlot = problem.slot
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("“\(problem.param)”").font(.callout.weight(.semibold))
                        Text(problem.reason).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                            .help("Go to the slot with this problem")
            }
        }
    }
}
