//
//  MPC_UI_StudioApp.swift
//  MPC UI Studio
//
//  Created by Daxmatic on 24/12/2026.
//

import AppKit
import SwiftUI

@main
struct MPC_UI_StudioApp: App {
    @State private var model: AppModel

    init() {
        // The Studio is one window per project; the system tab bar only takes space from the toolbar.
        NSWindow.allowsAutomaticWindowTabbing = false
        // Bring data saved under the app's old name across before the model reads it.
        AppSupport.migrateFromLegacyName()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .frame(minWidth: 1280, minHeight: 740)
                .task { await model.bootstrap() }
        }
        .defaultSize(width: 1440, height: 900)
        .commands { AppCommands(model: model) }

        // Help and tutorial: one window, opened from the Help menu.
        WindowGroup("Plugin Studio Help", id: HelpView.windowID, for: String.self) { $topic in
            HelpView(initialTopic: topic.flatMap { id in HelpTopic.all.first { $0.id == id } })
        }
        .defaultSize(width: 900, height: 680)
    }
}
