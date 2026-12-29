//
//  MIDIView.swift
//  MPC UI Studio
//
//  Map a MIDI controller to the MPC. Choose the controller, press Learn on
//  a Q-Link, pad or button and use the control on the device; the .ini and
//  .lua are generated and checked with the MPC SDK's own checker. Nothing is
//  installed, and nothing is sent to the device, unless you ask.
//

import AppKit
import SwiftUI

struct MIDIView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.controllers.isOpen {
                ControllerEditorView(editor: model.controllers)
            } else {
                ControllerStartView(editor: model.controllers)
            }
        }
        .navigationTitle("MIDI")
        .navigationSubtitle(model.controllers.isOpen ? model.controllers.project.device : "")
        .onAppear {
            model.controllers.root = ControllerStore.defaultRoot(projects: model.toolchain.projectsURL)
            model.controllers.defaultManufacturer = model.toolchain.manufacturer
        }
    }
}

// MARK: - Start

struct ControllerStartView: View {
    @Bindable var editor: ControllerEditor

    var body: some View {
        let saved = editor.saved
        ContentUnavailableView {
            Label("MIDI controllers", systemImage: "pianokeys")
        } description: {
            Text("Choose your controller, press Learn on a Q-Link, pad or button, and get the .ini and .lua script the MPC needs. Projects are saved in \(editor.root.path).")
        } actions: {
            Button { editor.newProject() } label: { Label("New controller", systemImage: "plus") }
                .help("Start a new controller project")
                .buttonStyle(.borderedProminent)
            if !saved.isEmpty {
                PopoverMenu(keepsButtonStyle: true) {
                    Label("Open saved", systemImage: "folder")
                } content: { close in
                    ForEach(saved, id: \.self) { url in
                        PopoverMenuItem(title: url.lastPathComponent) { close(); editor.open(url) }
                    }
                }
                    .help("Open a controller project you saved before")
            }
        }
    }
}

// MARK: - Editor shell

enum MIDITab: String, CaseIterable, Identifiable {
    case map = "Map", lights = "Lights", output = "Output"
    var id: String { rawValue }
}

struct ControllerEditorView: View {
    @Bindable var editor: ControllerEditor
    @State private var tab = MIDITab.map

    var body: some View {
        VStack(spacing: 0) {
            MIDITopBar(editor: editor, tab: $tab)
            Divider()
            if editor.learnNote != nil { MIDILearnStrip(editor: editor); Divider() }
            HStack(spacing: 0) {
                ScrollView {
                    Group {
                        switch tab {
                        case .map: MIDIMapTab(editor: editor)
                        case .lights: MIDILightsTab(editor: editor)
                        case .output: MIDIOutputTab(editor: editor)
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: 920, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                Divider()
                MIDIMonitorPanel(editor: editor).frame(width: 270)
            }
        }
        .onAppear {
            editor.startMIDI()
            editor.syncSelectionWithProject()
        }
        .onDisappear { editor.stopLearning() }
        .onChange(of: editor.midi.devices) { _, _ in editor.syncSelectionWithProject() }
        .alert("Something went wrong", isPresented: Binding(
            get: { editor.errorMessage != nil }, set: { if !$0 { editor.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) { editor.errorMessage = nil }
        } message: { Text(editor.errorMessage ?? "") }
    }
}
