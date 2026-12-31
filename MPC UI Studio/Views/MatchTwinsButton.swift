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
                  ? "Nothing on this page has a twin on another page (Osc B Pitch and Osc A Pitch, Env 1 and Env 2)"
                  : "Put the \(count) component\(count == 1 ? "" : "s") with a twin on another page in the same slots as \(count == 1 ? "its twin" : "their twins"), so this page reads like that one")
    }
}
