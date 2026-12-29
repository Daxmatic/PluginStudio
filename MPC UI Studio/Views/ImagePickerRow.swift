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
            Menu {
                Button("None") { set("") }
                Divider()
                ForEach(images, id: \.self) { name in
                    Button(name) { set(name) }
                }
            } label: {
                Text(current.isEmpty ? "None" : (current as NSString).lastPathComponent)
                    .lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.borderlessButton)
                .help("Choose a picture from the skin folder")
        }
        .task(id: skin.revision) { images = await Self.listImages(in: skin.folder) }
    }

    @concurrent
    private static func listImages(in folder: URL) async -> [String] {
        SkinDocument.images(in: folder)
    }
}
