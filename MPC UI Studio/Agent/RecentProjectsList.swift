//
//  RecentProjectsList.swift
//  MPC UI Studio
//
//  The five plugins worked on last, as a compact list: one click on a line opens it in the Studio.
//  Used on the Agent page, the app's start page.
//

import SwiftUI

struct RecentProjectsList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let projects = model.recentProjects
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent").font(.headline)
                Spacer()
                Button("Open Folder…", systemImage: "folder") { model.chooseAndOpenProject() }
                    .buttonStyle(.link)
                    .help("Open any plugin project or skin folder (⌘O)")
            }
            if projects.isEmpty {
                Text("No plugins yet. Your first one appears here.").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(projects.enumerated()), id: \.element) { index, url in
                        if index > 0 { Divider().padding(.leading, 44) }
                        RecentProjectRow(url: url) { model.openProject(url) }
                    }
                }
                .background(.background.secondary, in: .rect(cornerRadius: 10))
            }
        }
    }
}

/// One recent project: the whole line opens it.
struct RecentProjectRow: View {
    let url: URL
    let open: () -> Void
    @State private var hovering = false

    private var isPlugin: Bool { PluginProject(root: url).hasPluginManifest }
    private var place: String { (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: isPlugin ? "shippingbox" : "folder")
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent)
                    Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(.rect)
            .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Open \(url.lastPathComponent)")
        .accessibilityHint("Opens this project in the Studio")
    }
}
