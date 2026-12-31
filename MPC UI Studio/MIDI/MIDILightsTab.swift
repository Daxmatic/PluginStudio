//
//  MIDILightsTab.swift
//  MPC UI Studio
//
//  The Lights tab of the MIDI mapper: LED feedback to the controller.
//

import AppKit
import SwiftUI

struct MIDILightsTab: View {
    @Bindable var editor: ControllerEditor

    var body: some View {
        MIDISectionBlock(title: "Lights",
                     subtitle: "Follow what the MPC is doing on the controller's LEDs. The lit and dark values are the velocity or CC value the device expects. Many devices use them as colours: try values with Colours.") {
            if editor.project.leds.isEmpty {
                Text("No lights yet.").foregroundStyle(.secondary)
            }
            ForEach($editor.project.leds) { $rule in
                MIDILightRow(editor: editor, rule: $rule)
                Divider()
            }
            Button { editor.addLED() } label: { Label("Add light", systemImage: "plus") }
                .help("Add an LED that follows an MPC state")
                .buttonStyle(.borderless)
        }
    }
}

struct MIDILightRow: View {
    @Bindable var editor: ControllerEditor
    @Binding var rule: LEDRule
    @State private var showColours = false

    var body: some View {
        let learning = editor.learning == .light(rule.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Name", text: $rule.label).frame(width: 150)
                    .help("The name of the LED on the device")
                Picker("State", selection: Binding(get: { rule.state.category }, set: { rule.state = LEDState.make($0, track: rule.state.track ?? 1) })) {
                    ForEach(LEDCategory.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().frame(width: 160)
                .help("The MPC state the light shows")
                if rule.state.category.hasTrack {
                    Stepper(value: Binding(get: { rule.state.track ?? 1 }, set: { rule.state = LEDState.make(rule.state.category, track: $0) }), in: 1...128) {
                        Text("Track \(rule.state.track ?? 1)").monospacedDigit()
                    }
                    .frame(width: 130)
                    .help("Which track")
                }
                Spacer(minLength: 0)
                MIDIRowIssues(issues: editor.issues(for: rule.id))
                Button { editor.removeLED(rule.id) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .help("Remove this light")
            }
            HStack(spacing: 8) {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary).frame(width: 20)
                Picker("Message", selection: $rule.light.kind) {
                    ForEach(MIDITrigger.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 100)
                .help("The message that lights the LED")
                MIDINumberField(prompt: "Ch", value: $rule.light.channel).help("MIDI channel, 1–16")
                MIDINumberField(prompt: "No.", value: $rule.light.number).help("Note or CC number, 0–127")
                Button {
                    if learning { editor.stopLearning() } else { editor.startLearning(.light(rule.id)) }
                } label: { Text(learning ? "Listening…" : "From button") }
                    .controlSize(.small).buttonStyle(.bordered)
                    .tint(learning ? Color.accentColor : nil)
                    .disabled(!editor.midi.isRunning)
                    .help("Press the button this LED sits on: many devices light it with the button's own number")
                Picker("Output", selection: $rule.outputIndex) {
                    if editor.project.outputs.isEmpty { Text("No output").tag(0) }
                    ForEach(Array(editor.project.outputs.enumerated()), id: \.offset) { index, port in
                        Text("Out \(index + 1) · \(port.names.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "")").tag(index)
                    }
                    if !editor.project.outputs.indices.contains(rule.outputIndex), !editor.project.outputs.isEmpty {
                        Text("Out \(rule.outputIndex + 1) (missing)").tag(rule.outputIndex)
                    }
                }
                .labelsHidden().frame(width: 210)
                .help("Which output port the message goes to: the order of the output lines in the .ini")
                Text("Lit").foregroundStyle(.secondary)
                MIDINumberField(prompt: "Lit", value: $rule.onValue, width: 46).help("Value that lights the LED, 0–127")
                Text("Dark").foregroundStyle(.secondary)
                MIDINumberField(prompt: "Dark", value: $rule.offValue, width: 46).help("Value that turns the LED off, 0–127")
                Button { showColours = true } label: { Label("Colours", systemImage: "paintpalette") }
                    .controlSize(.small)
                    .help("Send values to the LED to see which one gives which colour")
                    .popover(isPresented: $showColours) { MIDILEDValueGrid(editor: editor, rule: $rule) }
            }
        }
        .padding(.vertical, 2)
    }
}

/// 0…127 as buttons: each sends that value to the LED, so the colour can be read off the device.
struct MIDILEDValueGrid: View {
    @Bindable var editor: ControllerEditor
    @Binding var rule: LEDRule
    @State private var lastSent: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try values on \(rule.label)").font(.headline)
            Text("Click a value and look at the LED. Many devices only show lights in a special mode (for example a DAW or programmer mode), and they may use another channel for colours.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: 420, alignment: .leading)
            if editor.midi.destinationID == nil {
                Label("Choose your controller in the top bar first. Tests only go to it.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 4), count: 8), spacing: 4) {
                ForEach(0..<128, id: \.self) { value in
                    Button("\(value)") { send(value) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(value == lastSent ? Color.accentColor : nil)
                        .monospacedDigit()
                        .help("Send \(value) to \(rule.light.summary)")
                }
            }
            HStack {
                Button("Use \(lastSent.map(String.init) ?? "–") as lit") { if let v = lastSent { rule.onValue = v } }
                    .disabled(lastSent == nil)
                    .help("Use the last value you tried for the lit LED")
                Button("Use \(lastSent.map(String.init) ?? "–") as dark") { if let v = lastSent { rule.offValue = v } }
                    .disabled(lastSent == nil)
                    .help("Use the last value you tried for the dark LED")
                Spacer()
                Button("Send dark (\(rule.offValue))") { send(rule.offValue) }
                    .help("Send the current dark value to turn the LED off")
            }
            if let error = editor.midi.error {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(16)
    }

    private func send(_ value: Int) {
        if editor.midi.send(rule.light, value: value) { lastSent = value }
    }
}
