//
//  ColourEdit.swift
//  MPC UI Studio
//
//  One shared colour panel for every colour field in the Studio. A field names itself and how to read and
//  write its colour; the panel that slides in beside the Inspector edits whichever field was clicked last.
//

import SwiftUI

/// The colour field being edited.
struct ColourEdit {
    /// Identifies the field, so it can show it is the one being edited.
    let id: String
    let title: String
    let supportsOpacity: Bool
    let read: () -> RGBA
    let write: (RGBA) -> Void
}

/// A colour field: a swatch, the name and the hex. Clicking opens the shared panel on this field.
struct ColourField: View {
    @Environment(AppModel.self) private var model
    let id: String
    let title: String
    var supportsOpacity = true
    /// Show the swatch alone, for tight places.
    var compact = false
    let read: () -> RGBA
    let write: (RGBA) -> Void

    private var isActive: Bool { model.colourEdit?.id == id }

    var body: some View {
        Button {
            model.colourEdit = isActive ? nil : ColourEdit(id: id, title: title, supportsOpacity: supportsOpacity, read: read, write: write)
        } label: {
            HStack(spacing: 8) {
                Circle().fill(read().color).frame(width: 16, height: 16).overlay { Circle().strokeBorder(.black.opacity(0.25)) }
                if !compact {
                    Text(title)
                    Spacer()
                    Text(read().hex).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2).padding(.horizontal, 6)
            .background(isActive ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(compact ? title : "Edit \(title)")
        .accessibilityLabel(title)
        .accessibilityValue(read().hex)
    }
}

/// The panel itself: it slides in from the Inspector's side and stays until closed.
struct ColourSidePanel: View {
    @Environment(AppModel.self) private var model
    let edit: ColourEdit

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(edit.title).font(.headline).lineLimit(1)
                Spacer()
                Button { model.colourEdit = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Close the colour panel")
            }
            InlineColourPicker(colour: Binding(get: { edit.read() }, set: { edit.write($0) }), supportsOpacity: edit.supportsOpacity)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 250)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial)
        .overlay(alignment: .leading) { Divider() }
    }
}
