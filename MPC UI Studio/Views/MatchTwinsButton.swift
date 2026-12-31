//
//  MatchTwinsButton.swift
//  MPC UI Studio
//
//  Lays the current page out like the page of its twins (Osc B like Osc A).
//

import SwiftUI

struct MatchTwinsButton: View {
    let skin: SkinDocument
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = skin.twinCount
        Button("Match Twins’ Layout", systemImage: "rectangle.on.rectangle", action: model.matchTwins)
            .disabled(!skin.isEditable || count == 0)
            .help(count == 0
                  ? "Nothing here has a twin (A Pitch and B Pitch, Env 1 and Env 2) in another Q-Link area or on another page"
                  : "Lay out each twin section the same way: B in its Q-Link area as A is in its own (or as its twins are on another page), so the same knob edits the same control")
    }
}
