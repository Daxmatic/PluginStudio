//
//  ImagePickerRow.swift
//  MPC UI Studio
//
//  Choose one of the skin folder's pictures for a widget or the page.
//

import SwiftUI

struct ImagePickerRow: View {
    let skin: SkinDocument
    let title: String
    let current: String
    let set: (String) -> Void
    /// Listed off the main thread, again after each edit (applying a style or Fix all adds pictures).
    @State private var images: [String] = []

    var body: some View {
        LabeledContent(title) {
            PopoverMenu {
                HStack(spacing: 3) {
                    Text(current.isEmpty ? "None" : (current as NSString).lastPathComponent)
                        .lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.down").font(.caption2)
                }
            } content: { close in
                PopoverMenuItem(title: "None", isChecked: current.isEmpty) { close(); set("") }
                Divider().padding(.vertical, 3)
                ForEach(images, id: \.self) { name in
                    PopoverMenuItem(title: name, isChecked: name == current) { close(); set(name) }
                }
            }
                .help("Choose a picture from the skin folder")
        }
        .task(id: skin.revision) { images = await Self.listImages(in: skin.folder) }
    }

    @concurrent
    private static func listImages(in folder: URL) async -> [String] {
        SkinDocument.images(in: folder)
    }
}
