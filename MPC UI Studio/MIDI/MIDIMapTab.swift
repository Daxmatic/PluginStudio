//
//  MIDIMapTab.swift
//  MPC UI Studio
//
//  The Map tab of the MIDI mapper: which control sends what.
//

import AppKit
import SwiftUI

struct MIDIMapTab: View {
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
        MIDISectionBlock(title: "Q-Links",
                     subtitle: "Laid out like the knobs on a 16-knob MPC. A knob or fader sets the Q-Link to its position; an endless encoder turns it step by step. Learn tells which one it is.") {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(gridNumbers(), id: \.self) { n in
                    MIDISlotTile(editor: editor, slot: .qlinkAbsolute(n), title: "Q\(n)")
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
        MIDISectionBlock(title: "Pads", subtitle: "The 16 MPC pads, as they sit on the MPC: pad 1 is bottom left. The pad bank follows the MPC's own selection.") {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(gridNumbers(), id: \.self) { n in
                    MIDISlotTile(editor: editor, slot: .mpcPad(n), title: "Pad \(n)")
                }
            }
        }
    }

    private var transport: some View {
        MIDISectionBlock(title: "Transport and edit", subtitle: "Buttons that run a sequencer or edit function.") {
            VStack(spacing: 0) {
                ForEach(ControllerAction.Transport.allCases, id: \.self) { t in
                    MIDISlotRow(editor: editor, slot: .transport(t), title: t.title)
                    Divider()
                }
            }
        }
    }

    private var buttons: some View {
        MIDISectionBlock(title: "MPC buttons", subtitle: "Every named button of the MPC's control surface, sorted by kind.") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(ControllerAction.buttonGroups, id: \.title) { group in
                    let mapped = group.names.filter { editor.binding(for: .control($0)) != nil }.count
                    DisclosureGroup {
                        VStack(spacing: 0) {
                            ForEach(group.names, id: \.self) { name in
                                MIDISlotRow(editor: editor, slot: .control(name), title: name)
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
        MIDISectionBlock(title: "Mixer", subtitle: "Faders and knobs for track volume and pan; buttons for mute, solo and record arm.") {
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
                    MIDISlotTile(editor: editor, slot: mixerKind.action(n), title: "Track \(n)")
                }
            }
        }
    }
}
