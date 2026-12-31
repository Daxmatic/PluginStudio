//
//  OrganiseButton.swift
//  MPC UI Studio
//
//  Opens Organise by group for the current page.
//

import SwiftUI

struct OrganiseButton: View {
    let skin: SkinDocument
    let rows: Bool
    @State private var showing = false

    var body: some View {
        Button("Organise by Group…", systemImage: "rectangle.3.group") { showing = true }
            .disabled(skin.organiseBlocker != nil)
            .help(skin.organiseBlocker ?? "Put each group of controls (Osc 1, Filter, Env…) on its own \(rows ? "rows" : "columns") with its own Q-Link area")
            .sheet(isPresented: $showing) {
                OrganiseByGroupSheet(skin: skin, rows: rows)
            }
    }
}
