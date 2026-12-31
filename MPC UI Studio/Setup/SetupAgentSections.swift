//
//  SetupAgentSections.swift
//  MPC UI Studio
//
//  The Setup screen sections for the agent: AGENTS.md instructions and the engine.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// AGENTS.md files to give the agent as extra guidance, each with its own on/off tick box.
struct AgentInstructionsSection: View {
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
struct AgentEngineSection: View {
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
