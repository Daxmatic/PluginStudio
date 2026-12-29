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

private struct ControllerStartView: View {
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

private enum MIDITab: String, CaseIterable, Identifiable {
    case map = "Map", lights = "Lights", output = "Output"
    var id: String { rawValue }
}

private struct ControllerEditorView: View {
    @Bindable var editor: ControllerEditor
    @State private var tab = MIDITab.map

    var body: some View {
        VStack(spacing: 0) {
            TopBar(editor: editor, tab: $tab)
            Divider()
            if editor.learnNote != nil { LearnStrip(editor: editor); Divider() }
            HStack(spacing: 0) {
                ScrollView {
                    Group {
                        switch tab {
                        case .map: MapTab(editor: editor)
                        case .lights: LightsTab(editor: editor)
                        case .output: OutputTab(editor: editor)
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: 920, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                Divider()
                MonitorPanel(editor: editor).frame(width: 270)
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

// MARK: - Top bar

private struct TopBar: View {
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

private extension TopBar {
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
private struct LearnStrip: View {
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

// MARK: - Live monitor

private struct MonitorPanel: View {
    @Bindable var editor: ControllerEditor

    var body: some View {
        let midi = editor.midi
        VStack(spacing: 0) {
            HStack {
                Text("Controls").font(.headline)
                Spacer()
                Button("Clear") { midi.clearHistory() }
                    .help("Clear the message list and the live values")
                    .disabled(midi.recent.isEmpty)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            if midi.recent.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform").font(.system(size: 30)).foregroundStyle(.tertiary)
                    Text("Nothing yet").font(.headline)
                    Text(midi.selectedDevice == nil ? "Choose your controller above."
                         : (midi.isConnected ? "Move a control on the device." : "The controller is not connected."))
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let error = midi.error {
                        Text(error).font(.caption).foregroundStyle(.orange)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(midi.recent) { entry in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(entry.message.summary).font(.system(size: 12, design: .monospaced))
                                Text(entry.source).font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

// MARK: - Shared pieces

/// An open section: a heading, a line of help, then the content. No box around it.
private struct SectionBlock<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.bold())
                if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct IssueList: View {
    let issues: [ControllerIssue]

    var body: some View {
        ForEach(issues) { issue in
            Label(issue.message, systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(issue.severity == .error ? Color.red : Color.orange)
        }
    }
}

private struct RowIssues: View {
    let issues: [ControllerIssue]

    var body: some View {
        if !issues.isEmpty {
            let isError = issues.contains { $0.severity == .error }
            Image(systemName: isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isError ? Color.red : Color.orange)
                .help(issues.map(\.message).joined(separator: "\n"))
        }
    }
}

private struct NumberField: View {
    let prompt: String
    @Binding var value: Int
    var width: CGFloat = 52

    var body: some View {
        TextField(prompt, value: $value, format: .number)
            .multilineTextAlignment(.trailing)
            .frame(width: width)
    }
}

/// The value a control last sent, as a bar: turn a knob and watch it move.
private struct LiveBar: View {
    let latest: MIDIService.Latest?
    var width: CGFloat = 70

    var body: some View {
        ProgressView(value: Double(latest?.value ?? 0), total: 127)
            .frame(width: width)
            .opacity(latest == nil ? 0.3 : 1)
            .help(latest.map { "Last value received: \($0.value)" } ?? "Nothing received yet. Move the control on the device")
    }
}

// MARK: - Slots

/// Learn, and the settings of one mapping.
private struct SlotActions: View {
    @Bindable var editor: ControllerEditor
    let slot: ControllerAction
    @State private var showSettings = false

    var body: some View {
        let learning = editor.isLearning(slot)
        HStack(spacing: 6) {
            Button {
                if learning { editor.stopLearning() } else { editor.startLearning(.slot(slot)) }
            } label: { Text(learning ? "Listening…" : "Learn") }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .tint(learning ? Color.accentColor : nil)
                .disabled(!editor.midi.isRunning)
                .help(learning ? "Click to stop listening" : "Then press the button or move the control on the device")
            Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                .controlSize(.small)
                .buttonStyle(.borderless)
                .help("Change the message by hand, or remove this mapping")
                .popover(isPresented: $showSettings) { SlotSettings(editor: editor, slot: slot) }
        }
    }
}

private struct SlotSettings: View {
    @Bindable var editor: ControllerEditor
    let slot: ControllerAction

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(slot.title).font(.headline)
            if let row = editor.binding(for: slot) {
                let binding = rowBinding(row.id)
                Picker("Message", selection: binding.trigger.kind) {
                    ForEach(slot.allowedKinds, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .help("Whether the control sends a note or a controller (CC)")
                HStack {
                    Text("Channel"); NumberField(prompt: "Ch", value: binding.trigger.channel)
                    Text("Number"); NumberField(prompt: "No.", value: binding.trigger.number)
                }
                if slot.category == .qlinkKnob || slot.category == .qlinkEndless {
                    Picker("Type", selection: Binding(get: { row.action.category }, set: { editor.setCategory($0, for: row.id) })) {
                        Text("Knob or fader").tag(ActionCategory.qlinkKnob)
                        Text("Endless encoder").tag(ActionCategory.qlinkEndless)
                    }
                    .help("A knob sets the Q-Link to its position; an endless encoder turns it step by step")
                }
                IssueList(issues: editor.issues(for: row.id))
                Button("Remove mapping", role: .destructive) { editor.unmap(slot) }
                    .help("Remove this control from the script")
            } else {
                Text("Not mapped yet. Use Learn, or enter the message by hand.").font(.callout).foregroundStyle(.secondary)
                Button("Map by hand") { editor.mapManually(slot) }
                    .help("Add a mapping with a placeholder message to edit")
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    private func rowBinding(_ id: UUID) -> Binding<ControlBinding> {
        Binding(
            get: { editor.project.bindings.first { $0.id == id } ?? ControlBinding(label: "", trigger: MIDITrigger(kind: .note, number: 0), action: slot) },
            set: { new in if let i = editor.project.bindings.firstIndex(where: { $0.id == id }) { editor.project.bindings[i] = new } })
    }
}

/// One slot as a tile: its name, what is mapped, the live value and Learn.
private struct SlotTile: View {
    @Bindable var editor: ControllerEditor
    let slot: ControllerAction
    let title: String

    var body: some View {
        let row = editor.binding(for: slot)
        let learning = editor.isLearning(slot)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.bold())
                if row?.action.category == .qlinkEndless { Text("endless").font(.caption2).foregroundStyle(.secondary) }
                Spacer()
                if let row { RowIssues(issues: editor.issues(for: row.id)) }
            }
            Text(row?.trigger.summary ?? "No control")
                .font(.caption)
                .foregroundStyle(row == nil ? Color.secondary.opacity(0.6) : Color.secondary)
                .lineLimit(1)
            LiveBar(latest: row.flatMap { editor.midi.latest[$0.trigger] }, width: .infinity)
            SlotActions(editor: editor, slot: slot)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(learning ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.background.secondary),
                    in: RoundedRectangle(cornerRadius: 10))
    }
}

/// One slot as a line, for lists such as transport and buttons.
private struct SlotRow: View {
    @Bindable var editor: ControllerEditor
    let slot: ControllerAction
    let title: String

    var body: some View {
        let row = editor.binding(for: slot)
        HStack(spacing: 12) {
            Text(title).frame(width: 190, alignment: .leading)
            Text(row?.trigger.summary ?? "No control")
                .font(.callout)
                .foregroundStyle(row == nil ? Color.secondary.opacity(0.6) : Color.secondary)
            Spacer()
            if let row {
                RowIssues(issues: editor.issues(for: row.id))
                LiveBar(latest: editor.midi.latest[row.trigger], width: 60)
            }
            SlotActions(editor: editor, slot: slot)
        }
        .padding(.vertical, 5)
    }
}

// MARK: - Map

private struct MapTab: View {
    @Bindable var editor: ControllerEditor
    @State private var mixerKind = MixerKind.volume
    @State private var mixerTracks = 16

    enum MixerKind: String, CaseIterable, Identifiable {
        case volume = "Volume", pan = "Pan", mute = "Mute", solo = "Solo", recArm = "Rec arm"
        var id: String { rawValue }
        func action(_ n: Int) -> ControllerAction {
            switch self {
            case .volume: .trackVolume(n)
            case .pan: .trackPan(n)
            case .mute: .trackMute(n)
            case .solo: .trackSolo(n)
            case .recArm: .trackRecArm(n)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            qlinks
            pads
            transport
            buttons
            mixer
        }
    }

    /// Four columns, laid out like the MPC's own knobs and pads: the highest numbers on top.
    private func gridNumbers() -> [Int] { [13, 14, 15, 16, 9, 10, 11, 12, 5, 6, 7, 8, 1, 2, 3, 4] }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    private var qlinks: some View {
        SectionBlock(title: "Q-Links",
                     subtitle: "Laid out like the knobs on a 16-knob MPC. A knob or fader sets the Q-Link to its position; an endless encoder turns it step by step. Learn tells which one it is.") {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(gridNumbers(), id: \.self) { n in
                    SlotTile(editor: editor, slot: .qlinkAbsolute(n), title: "Q\(n)")
                }
            }
            if editor.project.bindings.contains(where: { if case .qlinkRelative = $0.action { true } else { false } }) {
                HStack(spacing: 20) {
                    Stepper(value: $editor.project.endlessMagnitude, in: 0.25...8, step: 0.25) {
                        Text("Endless step size \(editor.project.endlessMagnitude, format: .number.precision(.fractionLength(0...2)))").monospacedDigit()
                    }
                    .help("How far each step of an endless encoder moves a Q-Link. The MPC's default is 1. Applies to every endless Q-Link of this controller")
                    Toggle("Fine steps", isOn: $editor.project.qlinkFineAdjust)
                        .help("Move Q-Links in fine steps with the endless encoders")
                }
            }
            let owners = editor.project.qlinkOwners.filter { $0.value.count > 1 }
            if !owners.isEmpty {
                Label("More than one control drives Q-Link \(owners.keys.sorted().map(String.init).joined(separator: ", ")).", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
            }
        }
    }

    private var pads: some View {
        SectionBlock(title: "Pads", subtitle: "The 16 MPC pads, as they sit on the MPC: pad 1 is bottom left. The pad bank follows the MPC's own selection.") {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(gridNumbers(), id: \.self) { n in
                    SlotTile(editor: editor, slot: .mpcPad(n), title: "Pad \(n)")
                }
            }
        }
    }

    private var transport: some View {
        SectionBlock(title: "Transport and edit", subtitle: "Buttons that run a sequencer or edit function.") {
            VStack(spacing: 0) {
                ForEach(ControllerAction.Transport.allCases, id: \.self) { t in
                    SlotRow(editor: editor, slot: .transport(t), title: t.title)
                    Divider()
                }
            }
        }
    }

    private var buttons: some View {
        SectionBlock(title: "MPC buttons", subtitle: "Every named button of the MPC's control surface, sorted by kind.") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(ControllerAction.buttonGroups, id: \.title) { group in
                    let mapped = group.names.filter { editor.binding(for: .control($0)) != nil }.count
                    DisclosureGroup {
                        VStack(spacing: 0) {
                            ForEach(group.names, id: \.self) { name in
                                SlotRow(editor: editor, slot: .control(name), title: name)
                                Divider()
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        HStack {
                            Text(group.title).font(.headline)
                            Text("\(mapped) of \(group.names.count) mapped").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private var mixer: some View {
        SectionBlock(title: "Mixer", subtitle: "Faders and knobs for track volume and pan; buttons for mute, solo and record arm.") {
            HStack(spacing: 16) {
                Picker("Control", selection: $mixerKind) {
                    ForEach(MixerKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 330)
                .help("Which track control to map")
                Stepper(value: $mixerTracks, in: 1...32) { Text("Tracks 1–\(mixerTracks)").monospacedDigit() }
                    .help("How many tracks to show")
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(1...mixerTracks, id: \.self) { n in
                    SlotTile(editor: editor, slot: mixerKind.action(n), title: "Track \(n)")
                }
            }
        }
    }
}

// MARK: - Lights

private struct LightsTab: View {
    @Bindable var editor: ControllerEditor

    var body: some View {
        SectionBlock(title: "Lights",
                     subtitle: "Follow what the MPC is doing on the controller's LEDs. The lit and dark values are the velocity or CC value the device expects. Many devices use them as colours: try values with Colours.") {
            if editor.project.leds.isEmpty {
                Text("No lights yet.").foregroundStyle(.secondary)
            }
            ForEach($editor.project.leds) { $rule in
                LightRow(editor: editor, rule: $rule)
                Divider()
            }
            Button { editor.addLED() } label: { Label("Add light", systemImage: "plus") }
                .help("Add an LED that follows an MPC state")
                .buttonStyle(.borderless)
        }
    }
}

private struct LightRow: View {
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
                RowIssues(issues: editor.issues(for: rule.id))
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
                NumberField(prompt: "Ch", value: $rule.light.channel).help("MIDI channel, 1–16")
                NumberField(prompt: "No.", value: $rule.light.number).help("Note or CC number, 0–127")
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
                NumberField(prompt: "Lit", value: $rule.onValue, width: 46).help("Value that lights the LED, 0–127")
                Text("Dark").foregroundStyle(.secondary)
                NumberField(prompt: "Dark", value: $rule.offValue, width: 46).help("Value that turns the LED off, 0–127")
                Button { showColours = true } label: { Label("Colours", systemImage: "paintpalette") }
                    .controlSize(.small)
                    .help("Send values to the LED to see which one gives which colour")
                    .popover(isPresented: $showColours) { LEDValueGrid(editor: editor, rule: $rule) }
            }
        }
        .padding(.vertical, 2)
    }
}

/// 0…127 as buttons: each sends that value to the LED, so the colour can be read off the device.
private struct LEDValueGrid: View {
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

// MARK: - Output

private struct OutputTab: View {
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
        SectionBlock(title: "Device",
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
            IssueList(issues: editor.generalIssues.filter {
                $0.message.contains("script name") || $0.message.contains("device name") || $0.message.contains("manufacturer")
            })
        }
    }

    /// The ports macOS reports for the chosen controller, with a switch for each one the script uses.
    private var controllerPorts: some View {
        let midi = editor.midi
        let found = midi.selectedDevice.map { midi.controllerPorts(of: $0) } ?? []
        return SectionBlock(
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
        SectionBlock(title: "MIDI ports",
                     subtitle: "The lines that go into the .ini, one per port and direction. Add the Windows names here, for example MIDIIN2 (Device) on an input line and MIDIOUT2 (Device) on an output line, separated by commas with no spaces around them. The order of the output lines is the port index used for lights.") {
            portList(title: "Inputs (MPC receives)", ports: $editor.project.inputs, input: true)
            portList(title: "Outputs (MPC sends)  ·  the order is the port index used for lights", ports: $editor.project.outputs, input: false)
            IssueList(issues: editor.generalIssues.filter { $0.message.contains("port") })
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
        return SectionBlock(title: "Generated files", subtitle: "Written next to controller.json every time you save a project without errors.") {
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
        return SectionBlock(title: "Check", subtitle: "Runs the MPC SDK's own checker on the generated files: the .ini rules MPC applies, a Lua syntax check and a lint against the API reference.") {
            IssueList(issues: editor.issues)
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
        SectionBlock(title: "Install", subtitle: "You decide what gets installed. Nothing is copied until you press the button.") {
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
