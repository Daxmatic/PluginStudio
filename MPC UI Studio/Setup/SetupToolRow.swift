//
//  SetupToolRow.swift
//  MPC UI Studio
//
//  One verified tool row on the Setup screen, with its status pill, Pillow fix and skill chips.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ToolRow<Extra: View>: View {
    enum PathKind { case folder, file }

    @Environment(AppModel.self) private var model
    let item: ToolchainItem
    @Binding var path: String
    let kind: PathKind
    let hint: String
    let extra: () -> Extra

    init(item: ToolchainItem, path: Binding<String>, kind: PathKind, hint: String,
         @ViewBuilder extra: @escaping () -> Extra) {
        self.item = item
        self._path = path
        self.kind = kind
        self.hint = hint
        self.extra = extra
    }

    /// Row without trailing accessory content.
    init(item: ToolchainItem, path: Binding<String>, kind: PathKind, hint: String) where Extra == EmptyView {
        self.init(item: item, path: path, kind: kind, hint: hint) { EmptyView() }
    }

    var body: some View {
        let state = model.toolchain.state(item)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.title3)
                    .frame(width: 28)
                    .foregroundStyle(.tint)
                Text(item.title).font(.headline)
                if !item.isRequiredForBuilding {
                    Text("agent only").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                Spacer()
                StatusPill(state: state)
            }
            Text(hint).font(.callout).foregroundStyle(.secondary)

            HStack {
                TextField("Path", text: $path)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .onSubmit { Task { await model.toolchain.validate(item) } }
                        .help("Path to the tool or folder. Press Return to check it")
                Button("Choose…") { choose() }
                    .help("Pick a different file or folder")
                Button("Check") { Task { await model.toolchain.validate(item) } }
                    .help("Test this entry again")
            }
            Text(state.detail)
                .font(.caption)
                .foregroundStyle(stateColour(state))
                .textSelection(.enabled)
            extra()
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(stateColour(state).opacity(0.35)))
    }

    private func stateColour(_ state: CheckState) -> Color {
        switch state {
        case .ok: .green
        case .failed: .red
        default: .secondary
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = kind == .folder
        panel.canChooseFiles = kind == .file
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent() }
        if panel.runModal() == .OK, let url = panel.url {
            path = url.path
            Task { await model.toolchain.validate(item) }
        }
    }
}

struct StatusPill: View {
    let state: CheckState

    var body: some View {
        HStack(spacing: 5) {
            switch state {
            case .checking:
                ProgressView().controlSize(.small)
                Text("Checking")
            case .ok:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Verified")
            case .failed:
                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                Text("Needs attention")
            case .unchecked:
                Image(systemName: "circle.dashed").foregroundStyle(.secondary)
                Text("Not checked")
            }
        }
        .font(.callout)
    }
}

/// Offers to install Pillow when that is the only thing missing from python3.
struct PillowFix: View {
    @Environment(AppModel.self) private var model
    @State private var output: String?
    @State private var busy = false

    var body: some View {
        if case .failed(let detail) = model.toolchain.state(.python), detail.contains("Pillow") {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    busy = true
                    Task {
                        output = await model.toolchain.installPillow()
                        busy = false
                    }
                } label: {
                    Label(busy ? "Installing…" : "Install Pillow", systemImage: "arrow.down.circle")
                }
                .disabled(busy)
                    .help("Install the Pillow image library into the configured python3. It is needed for previews")
                if let output {
                    Text(output).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }
    }
}

struct SkillChips: View {
    let names: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(names, id: \.self) { name in
                Text(name)
                    .font(.caption)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(name == "mpc-plugin-dev" ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.15), in: Capsule())
            }
        }
    }
}
