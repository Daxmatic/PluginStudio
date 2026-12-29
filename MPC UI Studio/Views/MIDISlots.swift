//
//  MIDISlots.swift
//  MPC UI Studio
//
//  The slot tiles, rows and settings of the MIDI mapper.
//

import AppKit
import SwiftUI

/// Learn, and the settings of one mapping.
struct MIDISlotActions: View {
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
                .popover(isPresented: $showSettings) { MIDISlotSettings(editor: editor, slot: slot) }
        }
    }
}

struct MIDISlotSettings: View {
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
                    Text("Channel"); MIDINumberField(prompt: "Ch", value: binding.trigger.channel)
                    Text("Number"); MIDINumberField(prompt: "No.", value: binding.trigger.number)
                }
                if slot.category == .qlinkKnob || slot.category == .qlinkEndless {
                    Picker("Type", selection: Binding(get: { row.action.category }, set: { editor.setCategory($0, for: row.id) })) {
                        Text("Knob or fader").tag(ActionCategory.qlinkKnob)
                        Text("Endless encoder").tag(ActionCategory.qlinkEndless)
                    }
                    .help("A knob sets the Q-Link to its position; an endless encoder turns it step by step")
                }
                MIDIIssueList(issues: editor.issues(for: row.id))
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
struct MIDISlotTile: View {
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
                if let row { MIDIRowIssues(issues: editor.issues(for: row.id)) }
            }
            Text(row?.trigger.summary ?? "No control")
                .font(.caption)
                .foregroundStyle(row == nil ? Color.secondary.opacity(0.6) : Color.secondary)
                .lineLimit(1)
            MIDILiveBar(latest: row.flatMap { editor.midi.latest[$0.trigger] }, width: .infinity)
            MIDISlotActions(editor: editor, slot: slot)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(learning ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.background.secondary),
                    in: RoundedRectangle(cornerRadius: 10))
    }
}

/// One slot as a line, for lists such as transport and buttons.
struct MIDISlotRow: View {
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
                MIDIRowIssues(issues: editor.issues(for: row.id))
                MIDILiveBar(latest: editor.midi.latest[row.trigger], width: 60)
            }
            MIDISlotActions(editor: editor, slot: slot)
        }
        .padding(.vertical, 5)
    }
}
