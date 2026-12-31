//
//  TabInspector.swift
//  MPC UI Studio
//
//  The Inspector with nothing selected: the page's name, background and theme recolouring.
//

import SwiftUI

struct TabInspector: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    @State private var confirmRecolour = false

    var body: some View {
        if let tab = skin.currentTab {
            SectionBox("Page") {
                LabeledContent("Name") {
                    TextField("Name", text: Binding(get: { tab.name }, set: { skin.setTabName($0, tab: tab) }))
                        .textFieldStyle(.roundedBorder)
                }
                LabeledContent("Function key") { Text("F\(tab.fnKeyIndex + 1)\(tab.fnKeySubIndex > 0 ? " · sub \(tab.fnKeySubIndex)" : "")") }
                LabeledContent("Controls") { Text("\(tab.nodes.filter { !$0.isContainer }.count)") }
            }
            SectionBox("Background") {
                ColourField(id: "tab.\(tab.id).background", title: "Colour",
                            read: { RGBA.fromARGB(tab.backgroundColour) ?? RGBA(0x000000, alpha: 0) },
                            write: { skin.setTabBackground(colour: $0.argbString, image: tab.backgroundImage ?? "", tab: tab) })
                ImagePickerRow(skin: skin, title: "Image", current: tab.backgroundImage ?? "") { name in
                    skin.setTabBackground(colour: tab.backgroundColour ?? "ff000000", image: name, tab: tab)
                }
                Button("Use \(model.theme.name) page colour") {
                    skin.setTabBackground(colour: model.theme.page.argbString, image: tab.backgroundImage ?? "", tab: tab)
                }
                    .help("Set the page background to the current theme's colour")
            }
            SectionBox("Theme") {
                Button { confirmRecolour = true } label: {
                    Label("Recolour skin to \(model.theme.name)…", systemImage: "paintpalette")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!skin.isEditable)
                Text("Maps backgrounds, text, bars and accents onto the theme. Pictures are not changed.")
                    .help("Map every colour in this skin onto the current theme. You can undo it")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .confirmationDialog("Recolour the whole skin?", isPresented: $confirmRecolour, titleVisibility: .visible) {
                let preview = skin.recolourPreview(to: model.theme)
                Button("Recolour \(preview.total) colours") {
                    let changed = skin.recolour(to: model.theme)
                    model.statusMessage = "Recoloured \(changed) colours to \(model.theme.name)"
                }
                    .help("Recolour the whole skin now. You can undo it")
                Button("Cancel", role: .cancel) {}
                    .help("Close without recolouring")
            } message: {
                let p = skin.recolourPreview(to: model.theme)
                Text("\(p.backgrounds) backgrounds, \(p.text) text, \(p.accents) accents and \(p.other) other colours become “\(model.theme.name)”. You can undo this.")
            }
            Text("Select a control on the canvas or in Layers to edit it.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
