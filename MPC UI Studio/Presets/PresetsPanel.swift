//
//  PresetsPanel.swift
//  MPC UI Studio
//
//  The plugin's factory presets: write them here, check them against the plugin, and let the SDK make the
//  MPC's preset files at build time. Presets players save on the MPC itself are not touched; they can be
//  imported here to become factory presets.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PresetsPanel: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument

    @State private var bank: PresetBank?
    @State private var selection: PresetEntry.ID?
    @State private var toolOutput: String?
    @State private var working = false
    @State private var saveError: String?
    /// Where presets imported from the MPC go when their file names carry no folder (kept between launches).
    @AppStorage("presetImportGroup") private var importGroup = ""
    @AppStorage("presetImportFolder") private var importFolder = "User"

    private var project: URL? { model.pluginProject?.root }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let project, let bank {
                    content(bank, project: project)
                } else {
                    ContentUnavailableView("No plugin project open", systemImage: "music.note.list",
                                           description: Text("Presets belong to a plugin project: open one to write its presets."))
                }
            }
            .padding(14)
        }
        .task(id: project) {
            bank = project.map { PresetBank(project: $0) }
            selection = bank?.entries.first?.id
            toolOutput = nil
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ bank: PresetBank, project: URL) -> some View {
        header(bank)
        if let error = bank.loadError { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.caption) }
        if bank.entries.isEmpty {
            ContentUnavailableView {
                Label("No presets yet", systemImage: "music.note.list")
            } description: {
                Text("Factory presets are made into the MPC's preset files when you build. Players save their own on the MPC.")
            } actions: {
                Button("Start with an Init preset") { start(bank) }.buttonStyle(.borderedProminent)
            }
        } else {
            list(bank)
            if let entry = bank.entries.first(where: { $0.id == selection }) {
                PresetEditor(bank: bank, entry: entry, params: skin.params)
            }
            issues(bank, project: project)
        }
        sdkTools(bank, project: project)
    }

    private func header(_ bank: PresetBank) -> some View {
        HStack {
            Text("Presets").font(.headline)
            Text("\(bank.entries.count)").foregroundStyle(.secondary)
            Spacer()
            if bank.isDirty { Label("Unsaved", systemImage: "circle.fill").font(.caption).foregroundStyle(.orange) }
            Button("Save", action: { save(bank) })
                .disabled(!bank.isDirty && bank.fileExists)
                .help("Write presets/presets.json in the project")
        }
    }

    private func list(_ bank: PresetBank) -> some View {
        let names = PresetRules.fileNames(for: bank.entries)
        let numbers = PresetRules.effectiveNumbers(bank.entries)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button { addPreset(bank) } label: { Label("Add", systemImage: "plus") }
                Button {
                    if let entry = bank.entries.first(where: { $0.id == selection }) {
                        selection = bank.add(after: index(of: selection, in: bank), copying: entry).id
                    }
                } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    .disabled(selection == nil)
                Button { if let selection { bank.move(selection, by: -1) } } label: { Image(systemName: "arrow.up") }
                    .help("Move up").disabled(selection == nil)
                Button { if let selection { bank.move(selection, by: 1) } } label: { Image(systemName: "arrow.down") }
                    .help("Move down").disabled(selection == nil)
                Button(role: .destructive) {
                    if let selection { let next = neighbour(of: selection, in: bank); bank.remove(selection); self.selection = next }
                } label: { Image(systemName: "trash") }
                    .help("Delete the selected preset").disabled(selection == nil)
            }
            .controlSize(.small)
            VStack(spacing: 2) {
                ForEach(Array(bank.entries.enumerated()), id: \.element.id) { i, entry in
                    Button { selection = entry.id } label: {
                        HStack(spacing: 8) {
                            Text(String(format: "%03d", numbers[i])).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(entry.name.isEmpty ? "Unnamed" : entry.name).lineLimit(1)
                            Spacer(minLength: 4)
                            if !entry.folder.isEmpty {
                                Text(entry.group.isEmpty ? entry.folder : "\(entry.group) › \(entry.folder)")
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .padding(.vertical, 3).padding(.horizontal, 6)
                        .background(selection == entry.id ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(names[i])
                }
            }
        }
    }

    private func issues(_ bank: PresetBank, project: URL) -> some View {
        let found = PresetRules.check(bank.entries, params: skin.params, pluginHasPrograms: PresetTools.pluginHasBuiltInPrograms(in: project))
        return Group {
            if !found.isEmpty {
                SectionBox("Check (\(found.count))") {
                    ForEach(found) { issue in
                        Button { if let id = issue.preset { selection = id } } label: {
                            Label(issue.message, systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(issue.severity == .error ? .red : .orange)
                                .font(.caption).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func sdkTools(_ bank: PresetBank, project: URL) -> some View {
        SectionBox("With the SDK") {
            HStack {
                Button { Task { await run("check", bank: bank, project: project) } } label: { Label("Check", systemImage: "checkmark.shield") }
                    .help("Run the SDK's presets.py check on the project")
                Button { importFromMPC(bank, project: project) } label: { Label("Import from MPC…", systemImage: "square.and.arrow.down") }
                    .help("Bring in preset files a player saved on the MPC (.xpl); they are added at the end")
                if working { ProgressView().controlSize(.small) }
            }
            .controlSize(.small).disabled(working || !model.toolchain.isReadyForBuilding)
            HStack(spacing: 6) {
                Text("Imported presets go in").font(.caption)
                TextField("Group", text: $importGroup).frame(width: 90)
                Text("›").foregroundStyle(.secondary)
                TextField("Folder", text: $importFolder).frame(width: 90)
            }
            .textFieldStyle(.roundedBorder).controlSize(.small)
            .help("For presets whose file name has no group or folder, such as sounds saved on the MPC. A group needs a folder; leave the folder empty to keep them at the top level.")
            if !model.toolchain.isReadyForBuilding {
                Text("Set up the toolchain first (Setup).").font(.caption).foregroundStyle(.secondary)
            }
            Text("Presets are turned into the MPC's preset files by a build. The SDK needs the plugin built once before it can check them.")
                .font(.caption).foregroundStyle(.secondary)
            if let toolOutput {
                Text(toolOutput).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let saveError { Text(saveError).font(.caption).foregroundStyle(.red) }
        }
    }

    // MARK: Actions

    private func index(of id: PresetEntry.ID?, in bank: PresetBank) -> Int? {
        id.flatMap { id in bank.entries.firstIndex { $0.id == id } }
    }

    private func neighbour(of id: PresetEntry.ID, in bank: PresetBank) -> PresetEntry.ID? {
        guard let at = bank.entries.firstIndex(where: { $0.id == id }) else { return nil }
        let rest = bank.entries.filter { $0.id != id }
        return rest.isEmpty ? nil : rest[min(at, rest.count - 1)].id
    }

    /// A new preset after the selected one, already setting every parameter at its default, so it can be tuned
    /// without adding the parameters one by one.
    private func addPreset(_ bank: PresetBank) {
        let added = bank.add(after: index(of: selection, in: bank))
        bank.setAllParameters(of: added.id, params: skin.params)
        selection = added.id
    }

    private func start(_ bank: PresetBank) {
        bank.entries = [PresetEntry(name: "Init", number: 0)]
        selection = bank.entries.first?.id
        save(bank)
    }

    private func save(_ bank: PresetBank) {
        do { try bank.save(); saveError = nil; model.statusMessage = "Saved presets/presets.json" }
        catch { saveError = "Could not save: \(error.localizedDescription)" }
    }

    private func run(_ verb: String, bank: PresetBank, project: URL, extra: [String] = []) async {
        save(bank)
        working = true
        let result = await PresetTools.run(verb, project: project, extra: extra, tc: model.toolchain)
        working = false
        toolOutput = (result.ok ? "" : "Failed (exit \(result.status))\n") + result.combined
    }

    private func importFromMPC(_ bank: PresetBank, project: URL) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xpl") ?? .data]
        panel.allowsMultipleSelection = true
        panel.message = "Choose preset files (.xpl) saved on the MPC for this plugin"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let before = bank.entries.count
        Task {
            await run("import", bank: bank, project: project, extra: panel.urls.map(\.path))
            bank.load()
            if bank.placeImported(from: before, group: importGroup, folder: importFolder) > 0 { save(bank) }
            selection = bank.entries.last?.id
        }
    }
}
