//
//  SetupMPCSections.swift
//  MPC UI Studio
//
//  The Setup screen sections for the MPC itself and for the manufacturer name.
//

import SwiftUI

/// What the MPC itself needs. The app can't check these settings, so they are listed with a link to the full help page.
struct YourMPCSection: View {
    @Environment(\.openWindow) private var openWindow

    private let items: [(symbol: String, title: String, detail: String)] = [
        ("arrow.down.circle", "MPC OS 3.10.1 or later",
         "Earlier versions can't load third-party plugins."),
        ("puzzlepiece.extension", "External Plugin Support on",
         "Preferences → Enhancements (Beta): turn on Enable Enhancements and External Plugin Support."),
        ("network", "Developer mode, to install from this app",
         "Preferences → Info: tap the version 3×, the serial number 2×, then the firmware version once. Without it, copy the plugin to VST2 Plugins on a USB drive or SD card.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your MPC").font(.title3.bold())
                Spacer()
                Button {
                    openWindow(id: HelpView.windowID, value: HelpTopic.mpc.id)
                } label: {
                    Label("Step by step…", systemImage: "questionmark.circle")
                }
                .help("Open the Your MPC help page: every setting, MPC Sample and the supported models")
            }
            Text("Set these once on the MPC itself. The app can't check them for you.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(items, id: \.title) { item in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).bold()
                        Text(item.detail).font(.callout).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: item.symbol).foregroundStyle(.tint).frame(width: 22)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Your name or brand, asked once and reused wherever a manufacturer is needed.
struct ManufacturerSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var tc = model.toolchain
        VStack(alignment: .leading, spacing: 12) {
            Text("Manufacturer").font(.title3.bold())
            TextField("Your name or brand", text: $tc.manufacturer)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 360)
                .help("Your name or brand, used as the default manufacturer for new plugins and MIDI controller scripts")
            Text("Used as the default for new plugins and MIDI controller scripts, so you only type it once.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}
