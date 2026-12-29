//
//  MIDISharedPieces.swift
//  MPC UI Studio
//
//  Small views the MIDI mapper tabs share: section blocks, issue lists, number fields and the live bar.
//

import AppKit
import SwiftUI

/// An open section: a heading, a line of help, then the content. No box around it.
struct MIDISectionBlock<Content: View>: View {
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

struct MIDIIssueList: View {
    let issues: [ControllerIssue]

    var body: some View {
        ForEach(issues) { issue in
            Label(issue.message, systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(issue.severity == .error ? Color.red : Color.orange)
        }
    }
}

struct MIDIRowIssues: View {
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

struct MIDINumberField: View {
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
struct MIDILiveBar: View {
    let latest: MIDIService.Latest?
    var width: CGFloat = 70

    var body: some View {
        ProgressView(value: Double(latest?.value ?? 0), total: 127)
            .frame(width: width)
            .opacity(latest == nil ? 0.3 : 1)
            .help(latest.map { "Last value received: \($0.value)" } ?? "Nothing received yet. Move the control on the device")
    }
}
