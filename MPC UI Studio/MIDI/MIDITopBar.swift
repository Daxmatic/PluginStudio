//
//  MIDITopBar.swift
//  MPC UI Studio
//
//  The controller bar of the MIDI mapper: device, connection status, and the learn strip.
//

import AppKit
import SwiftUI

struct MIDITopBar: View {
    @Bindable var editor: ControllerEditor
    @Binding var tab: MIDITab

    var body: some View {
        let midi = editor.midi
        HStack(spacing: 12) {
            Text("Controller")
            Picker("Controller", selection: Binding(get: { midi.selectedDevice }, set: { editor.selectController($0) })) {
                Text("None").tag(String?.none)
                if let current = midi.selectedDevice, !midi.devices.contains(current) {
                    Text("\(current) (not connected)").tag(String?.some(current))
                }
                ForEach(midi.devices, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .labelsHidden()
            .frame(width: 240)
            .help("The controller you are mapping. Its name and MIDI ports are filled in from what is connected, because they have to match for the MPC to load the script")
            Button { midi.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .help("Look for devices again")
            HStack(spacing: 6) {
                Circle().fill(midi.isConnected ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
                Text(connectionText(midi)).font(.caption).foregroundStyle(.secondary)
            }
            .help(portSummary(midi))
            Spacer()
            Picker("View", selection: $tab) {
                ForEach(MIDITab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 240)
            .help("Map the controls, set up the lights, or see the files and install")
            Button {
                do { try editor.save() } catch { editor.errorMessage = error.localizedDescription }
            } label: { Label(editor.isDirty ? "Save" : "Saved", systemImage: "square.and.arrow.down") }
                .help("Save the project and write the .ini and .lua next to it (⌘S)")
                .disabled(!editor.isDirty)
            PopoverMenu(title: "More", systemImage: "ellipsis.circle") { close in
                PopoverMenuItem(title: "New controller") { close(); editor.newProject() }
                ForEach(editor.saved, id: \.self) { url in
                    PopoverMenuItem(title: "Open \(url.lastPathComponent)") { close(); editor.open(url) }
                }
                Divider().padding(.vertical, 3)
                PopoverMenuItem(title: "Close") { close(); editor.close() }
            }
            .help("Start another controller, open a saved one, or close this one")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}

extension MIDITopBar {
    func connectionText(_ midi: MIDIService) -> String {
        guard midi.isConnected, let device = midi.selectedDevice else { return "Not connected" }
        let count = midi.controllerPorts(of: device).count
        return "Connected · \(count) port\(count == 1 ? "" : "s")"
    }

    /// The ports behind the status, so it is clear what is connected.
    func portSummary(_ midi: MIDIService) -> String {
        guard let device = midi.selectedDevice else { return "Choose a controller" }
        let ports = midi.controllerPorts(of: device)
        return ports.isEmpty ? "No ports found for \(device)" : ports.map(\.title).joined(separator: "\n")
    }
}

/// What the last learn found, always in view while mapping a long page.
struct MIDILearnStrip: View {
    @Bindable var editor: ControllerEditor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: editor.learning == nil ? "checkmark.circle" : "dot.radiowaves.left.and.right")
                .foregroundStyle(editor.learning == nil ? Color.secondary : Color.accentColor)
            Text(editor.learnNote ?? "").font(.callout).lineLimit(3)
            Spacer()
            if editor.learning != nil {
                Button("Stop") { editor.stopLearning() }.help("Stop listening")
            } else {
                Button { editor.dismissLearnNote() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).help("Hide this message")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(Color.accentColor.opacity(editor.learning == nil ? 0.05 : 0.12))
    }
}
