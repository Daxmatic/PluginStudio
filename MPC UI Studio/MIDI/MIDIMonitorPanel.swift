//
//  MIDIMonitorPanel.swift
//  MPC UI Studio
//
//  The live MIDI monitor of the MIDI mapper.
//

import AppKit
import SwiftUI

struct MIDIMonitorPanel: View {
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
