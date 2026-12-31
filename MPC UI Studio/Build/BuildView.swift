//
//  BuildView.swift
//  MPC UI Studio
//
//  Build, test, preview and validate with the SDK's own tools, then install
//  only when you say so.
//

import AppKit
import SwiftUI

struct BuildView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    /// Shared with the Studio, so building here builds the project being edited there.
    private var runner: BuildRunner { model.build }
    @State private var expanded: Set<String> = []
    @State private var pendingInstall: BuildRunner.MPCDevice?
    @State private var showPreviews = false

    var body: some View {
        Group {
            if !model.toolchain.isReadyForBuilding {
                SetupRequiredView(feature: "Building")
            } else {
                content
            }
        }
        .navigationTitle("Build")
        .onAppear {
            if runner.project == nil { runner.project = model.pluginProject?.root }
        }
    }

    private var content: some View {
        @Bindable var runner = runner
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                projectHeader

                if runner.project != nil {
                    HStack {
                        Button {
                            Task { await runner.runAll(model.toolchain) }
                        } label: { Label("Run all steps", systemImage: "play.fill") }
                            .help("Run build, test and validate in order")
                            .buttonStyle(.borderedProminent)
                            .disabled(runner.isRunning)
                        if runner.isRunning {
                            Button(role: .destructive) { runner.cancel() } label: { Label("Stop", systemImage: "stop.fill") }
                                .help("Stop the running step")
                        }
                        Spacer()
                    }
                    BuildTargetsRow(runner: runner)

                    installSection

                    VStack(spacing: 10) {
                        ForEach(runner.steps) { step in stepRow(step) }
                    }

                    if !runner.previews.isEmpty { previewGallery }
                }
            }
            .padding(28)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog(
            pendingInstall.map { "Install on \($0.name)?" } ?? "",
            isPresented: Binding(get: { pendingInstall != nil }, set: { if !$0 { pendingInstall = nil } }),
            titleVisibility: .visible
        ) {
            if let device = pendingInstall {
                Button("Install") {
                    Task { await runner.install(on: device, model.toolchain) }
                    pendingInstall = nil
                }
                .help("Install the plugin on this MPC")
                Button("Cancel", role: .cancel) { pendingInstall = nil }
            }
        } message: {
            Text("This copies \(runner.project?.lastPathComponent ?? "the plugin") into the VST2 Plugins folder on \(runner.installDrive.trimmingCharacters(in: .whitespaces).isEmpty ? "that MPC's internal storage" : "the drive \u{201C}\(runner.installDrive.trimmingCharacters(in: .whitespaces))\u{201D} of that MPC"). Nothing else on the device is changed.")
        }
    }

    // MARK: Project

    private var projectHeader: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Build & Test").font(.largeTitle.bold())
                if let project = runner.project {
                    Label(project.lastPathComponent, systemImage: "shippingbox").foregroundStyle(.secondary)
                    switch PluginProject(root: project).uiSource {
                    case .handWritten:
                        Label("UI: built from the skins/ folder you edit in the Studio (ui.json is not used).", systemImage: "paintbrush.pointed")
                            .font(.callout).foregroundStyle(.secondary)
                    case .generated:
                        Label("UI: generated from ui.json.", systemImage: "rectangle.grid.3x2")
                            .font(.callout).foregroundStyle(.secondary)
                    case .none:
                        EmptyView()
                    }
                } else {
                    Text("Choose a plugin project to build.").foregroundStyle(.secondary)
                }
            }
            Spacer()
            PopoverMenu {
                Label("Project", systemImage: "folder")
            } content: { close in
                ForEach(model.listProjects(), id: \.self) { url in
                    PopoverMenuItem(title: url.lastPathComponent, isChecked: runner.project == url) {
                        close(); runner.project = url; runner.loadPreviews(url)
                    }
                }
            }
                .help("Choose which plugin project to build")
        }
    }

    // MARK: Steps

    private func stepRow(_ step: BuildRunner.Step) -> some View {
        let isOpen = expanded.contains(step.id) || step.state == .running || step.state == .failed
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: step.symbol).font(.title3).frame(width: 28).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(step.kind.rawValue).font(.headline)
                    Text(step.detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                stateBadge(step.state)
                if step.kind == .params, step.state == .failed,
                   step.log.contains(where: { $0.contains("has no unit argument") }) {
                    Button("Add missing units") {
                        guard let project = runner.project else { return }
                        let n = ParamsChecker.addMissingUnits(in: project)
                        model.statusMessage = "Added an empty unit to \(n) parameter\(n == 1 ? "" : "s"). Set real units (Hz, dB, %) where they apply, then run the check again."
                    }
                    .help("Add an explicit empty unit \"\" to every parameter declared without one, as the SDK requires")
                    .disabled(runner.isRunning)
                }
                Button("Run") { Task { await runner.runStep(step.kind, model.toolchain) } }
                    .help("Run only this step")
                    .disabled(runner.isRunning)
                if !step.log.isEmpty {
                    Button { toggle(step.id) } label: { Image(systemName: isOpen ? "chevron.up" : "chevron.down") }
                        .help("Show or hide this step's log")
                        .buttonStyle(.borderless)
                }
            }
            if isOpen, !step.log.isEmpty {
                ScrollView {
                    Text(step.log.joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .padding(8)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func toggle(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    @ViewBuilder
    private func stateBadge(_ state: BuildRunner.StepState) -> some View {
        switch state {
        case .idle: Image(systemName: "circle.dashed").foregroundStyle(.secondary)
        case .running: ProgressView().controlSize(.small)
        case .passed: Label("Passed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Label("Failed", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }

    // MARK: Previews

    private var previewGallery: some View {
        DisclosureGroup(isExpanded: $showPreviews) {
            previewGrid.padding(.top, 8)
        } label: {
            Text("UI previews (\(runner.previews.count))").font(.title3.bold())
        }
    }

    private var previewGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Check every page with a choice control: each radio caption must fit inside its button.")
                .font(.callout).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                ForEach(runner.previews, id: \.self) { url in
                    VStack(alignment: .leading, spacing: 4) {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFit()
                        } placeholder: { ProgressView() }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(url.deletingPathExtension().lastPathComponent).font(.caption).foregroundStyle(.secondary)
                    }
                    .onTapGesture { NSWorkspace.shared.open(url) }
                }
            }
        }
    }

    // MARK: Install

    private var installSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Install").font(.title3.bold())
            Text("You decide what gets installed. Finding MPCs only listens on the network; installing asks first, every time.")
                .font(.callout).foregroundStyle(.secondary)

            HStack {
                Button { Task { await runner.discover(model.toolchain) } } label: {
                    Label(runner.isDiscovering ? "Looking…" : "Find MPCs", systemImage: "dot.radiowaves.left.and.right")
                }
                .disabled(runner.isDiscovering)
                if let project = runner.project, let output = runner.outputFolder(in: project) {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([output]) } label: {
                        Label("Show output folder", systemImage: "folder")
                    }
                }
            }

            InstallByAddressRow(runner: runner, canInstall: hasBuildOutput,
                                listDrives: { address in Task { await runner.listDrives(on: address, model.toolchain) } },
                                install: { pendingInstall = $0 })

            ForEach(runner.devices) { device in
                HStack {
                    Image(systemName: "pianokeys")
                    VStack(alignment: .leading) {
                        Text(device.name).font(.headline)
                        Text(device.address).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Install…") { pendingInstall = device }
                        .help("Install the built plugin on this MPC. You will be asked to confirm. Needs a successful build first")
                        .disabled(runner.isInstalling || !hasBuildOutput)
                }
                .padding(12)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
            }
            if let note = runner.discoveryNote { Text(note).font(.callout).foregroundStyle(.secondary) }
            if !runner.installLog.isEmpty {
                Text(runner.installLog.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
            }
            HStack(spacing: 6) {
                Text("Your MPC needs MPC OS 3.10.1 or later, External Plugin Support (Preferences → Enhancements (Beta)) and, to install from here, developer mode.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("How?") { openWindow(id: HelpView.windowID, value: HelpTopic.mpc.id) }
                    .buttonStyle(.link).font(.caption)
                    .help("Open the Your MPC help page")
            }

            Divider().padding(.vertical, 4)
            sshSection
        }
    }

    /// True once the project has been built, even in an earlier session.
    private var hasBuildOutput: Bool {
        runner.steps.first(where: { $0.kind == .build })?.state == .passed
            || runner.project.flatMap { runner.outputFolder(in: $0) } != nil
    }

    // MARK: Deploy over SSH

    private var deployTitle: String {
        if runner.isDeploying { return "Deploying…" }
        switch runner.deploySucceeded {
        case true?: return "Deployed"
        case false?: return "Deploy failed, try again"
        case nil: return "Deploy"
        }
    }

    private var deployIcon: String {
        switch runner.deploySucceeded {
        case true? where !runner.isDeploying: "checkmark.circle.fill"
        case false? where !runner.isDeploying: "xmark.octagon.fill"
        default: "paperplane"
        }
    }

    /// Green after a successful deployment, red after a failed one, the accent colour otherwise.
    private var deployTint: Color {
        guard !runner.isDeploying else { return .accentColor }
        switch runner.deploySucceeded {
        case true?: return .green
        case false?: return .red
        case nil: return .accentColor
        }
    }

    private var sshSection: some View {
        @Bindable var runner = runner
        let problem = SSHDeploy.validate(login: runner.sshLogin, folder: runner.sshFolder)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Deploy over SSH").font(.title3.bold())
            Text("Copies the built plugin folder to a folder on the MPC. Uses your SSH key (set it up once with ssh-copy-id); it never asks for a password.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                TextField("root@192.168.1.20", text: $runner.sshLogin)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                    .help("The MPC's login and address, for example root@192.168.1.20")
                TextField("Deployment folder on the MPC, e.g. /media/…/Plugins", text: $runner.sshFolder)
                    .textFieldStyle(.roundedBorder)
                    .help("A full path on the MPC. The plugin folder is copied into it")
            }
            Text("Deploy copies \(runner.project?.lastPathComponent ?? "the plugin")\u{2019}s built folder into \(runner.sshFolder.isEmpty ? "that folder" : runner.sshFolder) on the MPC. The plugin\u{2019}s folder there is replaced whole, so files the new build no longer has are removed; nothing else is changed.")
                .font(.caption).foregroundStyle(.orange)
            HStack {
                Button { Task { await runner.deployViaSSH(model.toolchain) } } label: {
                    Label(deployTitle, systemImage: deployIcon)
                }
                .buttonStyle(.borderedProminent)
                .tint(deployTint)
                .disabled(runner.isDeploying || problem != nil || !hasBuildOutput)
                .help(problem ?? (hasBuildOutput ? "Copy the built plugin to the MPC over SSH" : "Build the plugin first"))
                if let problem, runner.sshLogin != "root@" || !runner.sshFolder.isEmpty {
                    Text(problem).font(.caption).foregroundStyle(.orange)
                }
            }
            if !runner.deployLog.isEmpty {
                Text(runner.deployLog.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}
