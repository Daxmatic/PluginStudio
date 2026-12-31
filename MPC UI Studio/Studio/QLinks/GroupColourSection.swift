//
//  GroupColourSection.swift
//  MPC UI Studio
//
//  Colour by group: an outline around every card in the colour of its Q-Link focus area, so the rows (or
//  columns) of a controller can be told apart on the MPC's screen.
//

import SwiftUI

struct GroupColourSection: View {
    let skin: SkinDocument
    @State private var expanded = true

    private var settings: GroupOutline.Settings { skin.groupOutline ?? GroupOutline.Settings() }

    var body: some View {
        DisclosureGroup("Colour by group", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Outline the cards in their area's colour", isOn: Binding(
                    get: { skin.groupOutline != nil },
                    set: { skin.setGroupOutline($0 ? GroupOutline.Settings() : nil) }))
                    .help("Every card gets an outline in the colour of the focus area it sits in: the first area red, the second orange, the third yellow, the fourth green. The outlines follow the cards when they move or are fitted, on every page")
                if skin.groupOutline != nil {
                    ForEach(0..<GroupOutline.defaultColours.count, id: \.self) { i in
                        ColourField(id: "group-outline-\(i)", title: "Area \(i + 1)", supportsOpacity: false,
                                    read: { RGBA.fromARGB(settings.colours[i]) ?? RGBA(0xFFFFFF) },
                                    write: { colour in
                                        var next = settings
                                        next.colours[i] = colour.argbString
                                        skin.setGroupOutline(next)
                                    })
                    }
                    Stepper(value: Binding(get: { settings.thickness },
                                           set: { var next = settings; next.thickness = $0; skin.setGroupOutline(next) }),
                            in: GroupOutline.thicknessRange, step: 1) {
                        Text("Outline width: \(Int(settings.thickness)) px").monospacedDigit()
                    }
                }
                Text("Needs focus areas on the page. A card outside every area gets no outline.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(!skin.isEditable)
            .padding(.top, 4)
        }
    }
}
