//
//  MIDIOutputTab.swift
//  MPC UI Studio
//
//  The Output tab of the MIDI mapper: what the generated files contain and where they go.
//

import AppKit
import SwiftUI

struct MIDIOutputTab: View {
    @Environment(AppModel.self) private var model
    @Bindable var editor: ControllerEditor
    @State private var confirmInstall = false
    @State private var fileTab = FileTab.lua

    enum FileTab: String, CaseIterable, Identifiable {
        case ini = ".ini", lua = ".lua"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            device
            controllerPorts
            ports
            files
            check
            install
        }
    }

    private var device: some View {
        MIDISectionBlock(title: "Device",
                     subtitle: "Filled in when you choose the controller, because the MPC finds the controller by its port names. Only the script name is free.") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Device name")
                    TextField("My Controller", text: Binding(get: { editor.project.device }, set: { editor.setDevice($0) }))
                        .help("The device name the MPC shows. Choose your controller in the top bar to fill it in")
                }
                GridRow {
                    Text("Manufacturer")
                    TextField("Your name or brand", text: $editor.project.manufacturer)
                        .help("Starts as the manufacturer saved in Setup")
                }
                GridRow {
                    Text("Script name")
                    TextField("myController", text: $editor.project.scriptName)
                        .font(.system(.body, design: .monospaced))
                        .help("Base name of both files and of the Lua device table: lower-case first letter, then letters, digits and underscores")
                }
            }
            .frame(maxWidth: 520)
            if editor.project.manufacturer.trimmingCharacters(in: .whitespaces).isEmpty {
                Label("Set your manufacturer once in Setup and it is filled in here and for new plugins.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Use the Setup manufacturer") { editor.project.manufacturer = model.toolchain.manufacturer }
                    .disabled(model.toolchain.manufacturer.isEmpty)
                    .help("Copy the manufacturer from Setup")
            }
            MIDIIssueList(issues: editor.generalIssues.filter {
                $0.message.contains("script name") || $0.message.contains("device name") || $0.message.contains("manufacturer")
            })
        }
    }

    /// The ports macOS reports for the chosen controller, with a switch for each one the script uses.
    private var controllerPorts: some View {
        let midi = editor.midi
        let found = midi.selectedDevice.map { midi.controllerPorts(of: $0) } ?? []
        return MIDISectionBlock(
            title: "Ports on this controller",
            subtitle: "A controller can have several ports, such as a DAW port and a MIDI port. Each is an input and an output that belong together. The script only loads while every listed port is connected, so leave out the ones it doesn't need.") {
            if found.isEmpty {
                Text(midi.selectedDevice == nil ? "Choose your controller in the top bar to see its ports."
                     : "No ports found. The controller is not connected.")
                    .foregroundStyle(.secondary)
            }
            ForEach(found) { port in
                Toggle(isOn: Binding(get: { editor.usesPort(port) }, set: { editor.setPort(port, used: $0) })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(port.title).font(.headline)
                        if let input = port.input { Text("In (controller to MPC): \(input.title)").font(.caption).foregroundStyle(.secondary) }
                        if let output = port.output { Text("Out (MPC to controller): \(output.title)").font(.caption).foregroundStyle(.secondary) }
                        Text("Names: \(port.names.joined(separator: ", "))").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .toggleStyle(.checkbox)
                .help("List this port in the .ini")
            }
        }
    }

    private var ports: some View {
        MIDISectionBlock(title: "MIDI ports",
                     subtitle: "The lines that go into the .ini, one per port and direction. Add the Windows names here, for example MIDIIN2 (Device) on an input line and MIDIOUT2 (Device) on an output line, separated by commas with no spaces around them. The order of the output lines is the port index used for lights.") {
            portList(title: "Inputs (MPC receives)", ports: $editor.project.inputs, input: true)
            portList(title: "Outputs (MPC sends)  ·  the order is the port index used for lights", ports: $editor.project.outputs, input: false)
            MIDIIssueList(issues: editor.generalIssues.filter { $0.message.contains("port") })
        }
    }

    private func portList(title: String, ports: Binding<[ControllerPort]>, input: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(ports) { $port in
                HStack {
                    TextField("My Controller,My Controller MIDI 1", text: $port.nameList)
                        .font(.system(.body, design: .monospaced))
                        .help("All names this port can have, separated by commas")
                    Button { editor.removePort(port.id, input: input) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Remove this port")
                }
            }
            Button { editor.addPort(input: input) } label: { Label(input ? "Add input port" : "Add output port", systemImage: "plus") }
                .help("Add another port line")
                .buttonStyle(.borderless)
        }
    }

    private var files: some View {
        let generated = editor.generated
        return MIDISectionBlock(title: "Generated files", subtitle: "Written next to controller.json every time you save a project without errors.") {
            Picker("File", selection: $fileTab) {
                ForEach(FileTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 160)
            .help("Switch between the two generated files")
            ScrollView([.vertical, .horizontal]) {
                Text(fileTab == .ini ? generated.ini : generated.lua)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(height: 300)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var check: some View {
        let generated = editor.generated
        return MIDISectionBlock(title: "Check", subtitle: "Runs the MPC SDK's own checker on the generated files: the .ini rules MPC applies, a Lua syntax check and a lint against the API reference.") {
            MIDIIssueList(issues: editor.issues)
            HStack {
                Button {
                    Task { await editor.runCheck(sdk: model.toolchain.mpcSDKURL, python: model.toolchain.pythonPath) }
                } label: { Label(editor.isChecking ? "Checking…" : "Check with the SDK", systemImage: "checkmark.seal") }
                    .help("Run check_controller_script.py --strict on the generated files")
                    .disabled(editor.isChecking || generated.hasErrors)
                if editor.isChecking { ProgressView().controlSize(.small) }
            }
            if let result = editor.check {
                if let failure = result.failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else {
                    if result.passed {
                        Label("Passed: no errors, no warnings", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    ForEach(result.errors, id: \.self) { Label($0, systemImage: "xmark.octagon.fill").foregroundStyle(.red) }
                    ForEach(result.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    ForEach(result.notes, id: \.self) { Label($0, systemImage: "info.circle").foregroundStyle(.secondary) }
                }
            }
        }
    }

    private var install: some View {
        MIDISectionBlock(title: "Install", subtitle: "You decide what gets installed. Nothing is copied until you press the button.") {
            HStack {
                Button { confirmInstall = true } label: { Label("Install on this Mac…", systemImage: "desktopcomputer") }
                    .help("Copy the .ini and .lua into the desktop MPC software's user Devices folder")
                    .disabled(editor.generated.hasErrors)
                if let folder = editor.folder {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([folder]) } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    .help("Reveal the saved project folder; its files are ready to copy to a standalone MPC")
                }
            }
            Text("Desktop: afterwards choose Tools → Reload Controller Scripts in MPC. Standalone: copy the folder into the Devices folder of MPC Documents and switch the Unverified Controller Scripts enhancement off and on.")
                .font(.caption).foregroundStyle(.secondary)
            Text("The script has not been run in MPC. Check each control on the device, and tell me what to fix.")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .confirmationDialog("Install \(editor.project.scriptName) on this Mac?", isPresented: $confirmInstall, titleVisibility: .visible) {
            Button("Install") { editor.installOnThisMac() }
                .help("Copy the two files into the MPC software's Devices folder")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This copies \(editor.project.scriptName).ini and \(editor.project.scriptName).lua into a \(editor.project.scriptName) folder inside \(ControllerStore.desktopDevicesFolder.path). Other scripts there are left alone.")
        }
    }
}
