//
//  AgentView.swift
//  MPC UI Studio
//
//  Tell the agent what plugin you want.  It follows the mpc-plugin-dev skill
//  and both SDKs; the SDK workflow's required questions are asked up front.
//

import SwiftUI

struct AgentView: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @State private var brief = NewPluginBrief()
    @State private var showingBrief = false

    var body: some View {
        let agent = model.agent
        Group {
            if !model.isReadyForAgent {
                SetupRequiredView(feature: "The agent")
            } else if agent.items.isEmpty && !agent.isRunning {
                welcome
            } else {
                transcript(agent)
            }
        }
        .navigationTitle("Agent")
        .onAppear { openRequestedBrief() }
        .onChange(of: model.newPluginRequested) { _, _ in openRequestedBrief() }
        .toolbar {
            ToolbarItemGroup {
                let instructions = agent.settings.instructions
                Toggle(isOn: Binding(get: { instructions.enabled }, set: { instructions.enabled = $0 })) {
                    Label("AGENTS.md", systemImage: "doc.text")
                }
                .help(instructions.files.isEmpty
                      ? "Use imported AGENTS.md files. None imported yet: add them in Setup"
                      : "Send \(instructions.active.count) of \(instructions.files.count) imported AGENTS.md file(s) to the agent. Turn off to compare. Choose files in Setup")
                Button { showingBrief = true } label: { Label("New Plugin", systemImage: "plus.circle") }
                    .help("Start a new plugin: the agent asks for the basics, then builds it (⌘N)")
                    .disabled(!model.isReadyForAgent || agent.isRunning)
                PopoverMenu(title: "Open in Studio", systemImage: "paintbrush.pointed", keepsButtonStyle: true) { close in
                    ForEach(model.recentProjects, id: \.self) { url in
                        PopoverMenuItem(title: url.lastPathComponent) { close(); model.openProject(url) }
                    }
                    Divider().padding(.vertical, 3)
                    PopoverMenuItem(title: "Other Folder…") { close(); model.chooseAndOpenProject() }
                }
                    .help("Open a plugin project in the Studio to design its screen")
                Button { agent.reset() } label: { Label("Clear", systemImage: "trash") }
                    .help("Clear the conversation")
                    .disabled(agent.items.isEmpty || agent.isRunning)
            }
        }
        .onChange(of: showingBrief) { _, showing in
            // Start from the saved manufacturer so it is typed once.
            if showing, brief.manufacturer.isEmpty { brief.manufacturer = model.toolchain.manufacturer }
        }
        .sheet(isPresented: $showingBrief) {
            NewPluginSheet(brief: $brief) {
                showingBrief = false
                if model.toolchain.manufacturer.trimmingCharacters(in: .whitespaces).isEmpty {
                    model.toolchain.manufacturer = brief.manufacturer
                }
                agent.startNewPlugin(brief, toolchain: model.toolchain)
            }
        }
    }

    /// File > New Plugin… asks for the brief sheet, but only when the agent can take it.
    private func openRequestedBrief() {
        guard model.newPluginRequested else { return }
        model.newPluginRequested = false
        if model.isReadyForAgent, !model.agent.isRunning { showingBrief = true }
    }

    // MARK: Start page

    /// The app's start page: make a new plugin, pick up one you worked on, or ask the agent about the open one.
    /// Compact and aligned to the top left, like a Mac app's start list.
    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 12) {
                    Image("WelcomeArt")
                        .resizable().frame(width: 48, height: 48)
                        .clipShape(.rect(cornerRadius: 10))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Plugin Studio").font(.title2.weight(.semibold))
                        Text("Build a new plugin, or carry on with one.").foregroundStyle(.secondary)
                    }
                }

                Button { showingBrief = true } label: { Label("New Plugin…", systemImage: "plus.circle.fill") }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .help("The agent asks for the basics, then builds and tests the plugin. Nothing is installed without you (⌘N)")

                RecentProjectsList()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Ask the agent").font(.headline)
                    composer(model.agent)
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// Which folder the agent works in: the open plugin, or the projects folder when none is open.
    private var workingOn: some View {
        let folder = model.agent.workingDirectory.standardizedFileURL
        let isProjects = folder.path == model.toolchain.projectsURL.standardizedFileURL.path
        return Label(isProjects ? "Working in your projects folder" : "Working on \(folder.lastPathComponent)",
                     systemImage: isProjects ? "folder" : "shippingbox")
            .font(.caption).foregroundStyle(.secondary)
            .help(isProjects ? "No plugin is open, so the agent works in the projects folder: new plugins go there"
                             : "Requests go to this plugin, the one open in the Studio")
    }

    // MARK: Transcript

    private func transcript(_ agent: AgentSession) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(agent.items) { item in
                            ChatRow(item: item).id(item.id)
                        }
                        if agent.isRunning {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Working…").foregroundStyle(.secondary) }
                                .id("working")
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 860, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: agent.items.last?.text) { scroll(proxy, agent) }
                .onChange(of: agent.items.count) { scroll(proxy, agent) }
            }
            Divider()
            composer(agent).padding(14)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, _ agent: AgentSession) {
        withAnimation(.easeOut(duration: 0.15)) {
            if agent.isRunning { proxy.scrollTo("working", anchor: .bottom) }
            else if let last = agent.items.last { proxy.scrollTo(last.id, anchor: .bottom) }
        }
    }

    private func composer(_ agent: AgentSession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            workingOn
            composerField(agent)
        }
    }

    private func composerField(_ agent: AgentSession) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Describe a change, or ask a question…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .padding(10)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
                .onSubmit(send)
                    .help("Describe a change or ask a question, then press Return")
            if agent.isRunning {
                Button(role: .destructive) { agent.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .help("Stop the agent after its current step")
                    .controlSize(.large)
            } else {
                Button(action: send) { Label("Send", systemImage: "arrow.up.circle.fill") }
                    .help("Send your message (Return)")
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.isReadyForAgent)
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    private func send() {
        let text = draft
        draft = ""
        model.agent.send(text, toolchain: model.toolchain)
    }
}

// MARK: - Rows

private struct ChatRow: View {
    let item: ChatItem
    @State private var expanded = false

    var body: some View {
        switch item.kind {
        case .user:
            HStack {
                Spacer(minLength: 80)
                Text(item.text)
                    .padding(12)
                    .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
                    .textSelection(.enabled)
            }
        case .assistant:
            Text(markdown(item.text))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .tool(let name, let status):
            VStack(alignment: .leading, spacing: 6) {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 8) {
                        switch status {
                        case .running: ProgressView().controlSize(.mini)
                        case .done: Image(systemName: "checkmark.circle").foregroundStyle(.green)
                        case .failed: Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        Text(name).font(.callout.weight(.semibold))
                        Text(item.text).font(.system(.caption, design: .monospaced)).lineLimit(1).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if !item.detail.isEmpty { Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if expanded, !item.detail.isEmpty {
                    Text(item.detail)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(.background.secondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        case .notice(let isError):
            Label(item.text, systemImage: isError ? "exclamationmark.octagon.fill" : "info.circle")
                .foregroundStyle(isError ? .red : .secondary)
                .font(.callout)
        }
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

// MARK: - New plugin form

private struct NewPluginSheet: View {
    @Binding var brief: NewPluginBrief
    let start: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var dropTargeted = false

    /// Reference material: an old plugin folder, code or UI examples to rebuild with the current SDK rules.
    private var attachSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Rebuild from existing files").font(.headline)
                Spacer()
                Button("Attach Files or Folders…", systemImage: "paperclip", action: chooseAttachments)
                    .help("Attach an old plugin folder, code or UI examples. The agent reads them and rebuilds a fresh plugin by the current AGENTS.md rules. The originals are never changed.")
            }
            if brief.attachments.isEmpty {
                Text("Optional. Drop an old plugin folder, source files or UI images here, for example to move a plugin to a newer SDK.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(brief.attachments, id: \.self) { url in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable().frame(width: 16, height: 16)
                        Text(url.lastPathComponent).lineLimit(1)
                        Text(url.deletingLastPathComponent().path)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                        Spacer()
                        Button("Remove", systemImage: "xmark.circle.fill") {
                            brief.attachments.removeAll { $0 == url }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .help("Remove “\(url.lastPathComponent)” from the brief")
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(dropTargeted ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary, style: StrokeStyle(lineWidth: 1, dash: [4])))
        .dropDestination(for: URL.self) { urls, _ in
            brief.attach(urls.filter(\.isFileURL))
            return true
        } isTargeted: { dropTargeted = $0 }
    }

    private func chooseAttachments() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        panel.message = "Choose an old plugin folder, code or UI examples to rebuild as a fresh plugin."
        if panel.runModal() == .OK { brief.attach(panel.urls) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New Plugin").font(.title.bold())
            Text("The SDK workflow needs these answers before it starts, so the agent never has to guess.")
                .foregroundStyle(.secondary)

            Form {
                TextField("Manufacturer", text: $brief.manufacturer, prompt: Text("Your name or brand"))
                TextField("Plugin name", text: $brief.name, prompt: Text("e.g. Velvet Pad"))
                Picker("Type", selection: $brief.kind) {
                    Text("Instrument").tag(NewPluginBrief.Kind.instrument)
                    Text("Effect").tag(NewPluginBrief.Kind.effect)
                }
                .pickerStyle(.segmented)
                if brief.kind == .instrument {
                    Toggle("MPE (per-note bend, pressure, slide)", isOn: $brief.mpe)
                        .help("Support MPE: per-note pitch bend, pressure and slide")
                }
                Toggle("Also build for the MPC desktop software on this Mac", isOn: $brief.desktop)
                    .help("Also build the version that runs in the MPC desktop software")
                VStack(alignment: .leading) {
                    Text("What should it do?")
                    TextEditor(text: $brief.description)
                        .font(.body)
                        .frame(minHeight: 120)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .formStyle(.columns)

            attachSection

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    .help("Close without starting")
                Button("Start Building") { start() }
                    .help("Hand the brief to the agent and start building")
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!brief.isComplete)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}
