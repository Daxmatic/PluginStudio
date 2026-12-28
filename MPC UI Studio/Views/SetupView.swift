//
//  SetupView.swift
//  MPC UI Studio
//
//  The mandatory setup screen: SDK folders, skills, python3, Zig, the claude
//  CLI and the projects folder.  Each row is verified for real.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var tc = model.toolchain
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(tc)

                VStack(spacing: 12) {
                    ToolRow(item: .builderSDK, path: $tc.builderSDKPath, kind: .folder,
                            hint: "The mpc-plugin-builder-sdk folder (contains AGENTS.md and tools/).")
                    ToolRow(item: .mpcSDK, path: $tc.mpcSDKPath, kind: .folder,
                            hint: "The mpc-sdk folder: file formats, models and the wider MPC ecosystem.")
                    ToolRow(item: .skills, path: $tc.devSkillPath, kind: .folder,
                            hint: "Optional. Folder containing the mpc-plugin-dev SKILL.md. Leave it empty to work from the SDKs alone; when set, the agent must follow it.") {
                        if !tc.skillNames.isEmpty { SkillChips(names: tc.skillNames) }
                    }
                    ToolRow(item: .python, path: $tc.pythonPath, kind: .file,
                            hint: "The python3 that runs the SDK build, test and preview tools. Previews need Pillow.") {
                        PillowFix()
                    }
                    ToolRow(item: .zig, path: $tc.zigPath, kind: .file,
                            hint: "Zig cross-compiles the plugin for the MPC's arm64 and arm32 processors.")
                    ToolRow(item: .claude, path: $tc.claudePath, kind: .file,
                            hint: "The Claude CLI engine. Not needed when the agent runs on the Anthropic API below.")
                    ToolRow(item: .projects, path: $tc.projectsPath, kind: .folder,
                            hint: "Where new plugin projects are created. Never inside an SDK repository.")
                }

                YourMPCSection()

                ManufacturerSection()

                AgentEngineSection()

                AgentInstructionsSection()
            }
            .padding(28)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Setup")
    }

    @ViewBuilder
    private func header(_ tc: ToolchainConfig) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Toolchain")
                    .font(.largeTitle.bold())
                Text(tc.isReadyForBuilding
                     ? "Everything needed to build plugins is verified."
                     : "The agent follows both SDKs, and the mpc-plugin-dev skill when you set one. Everything except the skill and the Claude CLI must pass.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await tc.validateAll() }
            } label: {
                Label("Re-check all", systemImage: "arrow.clockwise")
                    .help("Check every tool and folder again")
            }
            .buttonStyle(.borderedProminent)
            .disabled(ToolchainItem.allCases.contains { tc.state($0).isChecking })
        }
    }
}

/// What the MPC itself needs. The app can't check these settings, so they are listed with a link to the full help page.
private struct YourMPCSection: View {
    @Environment(\.openWindow) private var openWindow

    private let items: [(symbol: String, title: String, detail: String)] = [
        ("arrow.down.circle", "MPC OS 3.10.1 or later",
         "Earlier versions can't load third-party plugins."),
        ("puzzlepiece.extension", "External Plugin Support on",
         "Preferences → Enhancements (Beta): turn on Enable Enhancements and External Plugin Support."),
        ("network", "Developer mode, to install from this app",
         "Preferences → Info: tap the version 3×, the serial number 2×, then the firmware version once. Without it, copy the plugin to VST2 Plugins on a USB drive or SD card.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your MPC").font(.title3.bold())
                Spacer()
                Button {
                    openWindow(id: HelpView.windowID, value: HelpTopic.mpc.id)
                } label: {
                    Label("Step by step…", systemImage: "questionmark.circle")
                }
                .help("Open the Your MPC help page: every setting, MPC Sample and the supported models")
            }
            Text("Set these once on the MPC itself. The app can't check them for you.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(items, id: \.title) { item in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).bold()
                        Text(item.detail).font(.callout).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: item.symbol).foregroundStyle(.tint).frame(width: 22)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Your name or brand, asked once and reused wherever a manufacturer is needed.
private struct ManufacturerSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var tc = model.toolchain
        VStack(alignment: .leading, spacing: 12) {
            Text("Manufacturer").font(.title3.bold())
            TextField("Your name or brand", text: $tc.manufacturer)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 360)
                .help("Your name or brand, used as the default manufacturer for new plugins and MIDI controller scripts")
            Text("Used as the default for new plugins and MIDI controller scripts, so you only type it once.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// AGENTS.md files to give the agent as extra guidance, each with its own on/off tick box.
private struct AgentInstructionsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var instructions = model.agent.settings.instructions
        let tc = model.toolchain
        let suggestions = instructions.suggestions(in: [tc.builderSDKPath, tc.mpcSDKPath, model.projectURL?.path ?? ""])
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("AGENTS.md instructions").font(.title3.bold())
                Spacer()
                Toggle("Use AGENTS.md files", isOn: $instructions.enabled)
                    .toggleStyle(.switch)
                    .help("Switch all imported AGENTS.md files on or off, to compare how the agent works with and without them")
            }
            Text("Extra guidance for the agent. Tick the files you want and compare the results. The mandatory workflow and hard rules always win over these files. Files are read each time the agent starts a turn.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach(instructions.files) { file in
                HStack(spacing: 10) {
                    Toggle("", isOn: Binding(get: { file.enabled }, set: { instructions.setEnabled($0, for: file) }))
                        .labelsHidden()
                        .help(file.enabled ? "This file is sent to the agent. Untick to leave it out" : "This file is not sent to the agent. Tick to include it")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.name).font(.callout.weight(.medium))
                        Text(file.location).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if !file.exists {
                        Label("Missing", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                            .help("This file can't be read, so nothing is sent from it")
                    }
                    Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless)
                        .help("Show this file in Finder")
                    Button { instructions.remove(file) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Remove this file from the list. The file itself is not deleted")
                }
                .opacity(instructions.enabled ? 1 : 0.5)
            }
            if instructions.files.isEmpty {
                Text("No files imported yet.").font(.callout).foregroundStyle(.secondary)
            }

            if !suggestions.isEmpty {
                Text("Found").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(suggestions, id: \.self) { url in
                    HStack {
                        Image(systemName: "doc.text")
                        Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(.callout).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Add") { instructions.add(url) }
                            .help("Import this AGENTS.md")
                    }
                }
            }

            Button { importFiles(into: instructions) } label: { Label("Import AGENTS.md…", systemImage: "square.and.arrow.down") }
                .help("Choose AGENTS.md files, or folders that contain one")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func importFiles(into instructions: AgentInstructions) {
        let panel = NSOpenPanel()
        panel.title = "Import AGENTS.md"
        panel.message = "Choose AGENTS.md files, or folders that contain one."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.plainText, .text, .folder, .data]
        guard panel.runModal() == .OK else { return }
        let added = panel.urls.filter { instructions.add($0) }.count
        if added < panel.urls.count {
            model.statusMessage = "Skipped \(panel.urls.count - added) item(s): already imported, or no AGENTS.md found"
        }
    }
}

/// Which engine runs the agent, and the API key for the Anthropic API engine.
private struct AgentEngineSection: View {
    @Environment(AppModel.self) private var model
    @State private var keyDraft = ""

    var body: some View {
        @Bindable var settings = model.agent.settings
        VStack(alignment: .leading, spacing: 12) {
            Text("Agent engine").font(.title3.bold())

            Picker("Engine", selection: $settings.engine) {
                ForEach(AgentSettings.Engine.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            if settings.engine == .api {
                Picker("Model", selection: $settings.model) {
                    ForEach(AgentSettings.models, id: \.id) { Text($0.name).tag($0.id) }
                }
                .frame(maxWidth: 360)

                HStack {
                    SecureField(settings.hasAPIKey ? "Key saved in the Keychain" : "Anthropic API key", text: $keyDraft)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 360)
                    Button("Save key") { settings.saveAPIKey(keyDraft); keyDraft = "" }
                        .help("Store the key in your Keychain")
                        .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    if settings.hasAPIKey {
                        Button("Remove", role: .destructive) { settings.clearAPIKey() }
                            .help("Delete the stored key from your Keychain")
                    }
                }
                Label(settings.hasAPIKey ? "Key stored in the Keychain." : "Add a key to use the API engine.",
                      systemImage: settings.hasAPIKey ? "checkmark.seal.fill" : "key")
                    .font(.caption)
                    .foregroundStyle(settings.hasAPIKey ? Color.green : Color.secondary)
                Text("The API engine reads the SDKs and the skill, writes only inside the projects folder, and never runs the install tools. Usage is billed to your API account.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Uses the claude command line tool you configured above, with your own Claude login.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ToolRow<Extra: View>: View {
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

private struct StatusPill: View {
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
private struct PillowFix: View {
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

private struct SkillChips: View {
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

/// Wrapping row layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? 600, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, frame) in result.frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x)
        }
        return (CGSize(width: maxX, height: y + rowHeight), frames)
    }
}

#Preview("Setup", traits: .fixedLayout(width: 960, height: 1500)) {
    SetupView()
        .environment(PreviewSupport.demoModel())
}
