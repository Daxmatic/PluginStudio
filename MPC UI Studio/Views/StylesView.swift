//
//  StylesView.swift
//  MPC UI Studio
//
//  Library > Styles: pick a look and apply it to the page on screen or to every page.
//  The wiring never changes; only the artwork and the page colours do.
//

import SwiftUI

struct StylesView: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument

    /// What a click asked for. Passed to the confirmation dialogs as data, because the dialog clears
    /// its own state before its button runs.
    private struct Request: Identifiable {
        let style: LibraryStyle
        let scope: AppModel.StyleScope
        var id: String { "\(style.id)-\(scope)" }
    }
    @State private var confirmAll: Request?
    @State private var customize: Request?
    /// What the last click did, shown in the panel so a click is never silent.
    @State private var result: String?

    private var library: StyleLibrary { model.styles }
    /// A project whose UI is generated from ui.json: it can be restyled once it is copied into skins/.
    private var needsCustomize: Bool { !skin.isEditable && model.pluginProject != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Styles").font(.headline)
                Text("Pick a look. Every control keeps its parameter, position, visibility and captions; only the artwork and page colours change. One undo step.")
                    .font(.caption).foregroundStyle(.secondary)
                StylePackActions(onInstalled: showResult)

                if needsCustomize {
                    Label("This UI is generated from ui.json. Applying a style copies it into skins/ first (you can go back to ui.json later).",
                          systemImage: "info.circle")
                        .font(.caption).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                } else if !skin.isEditable {
                    Label("This skin is read-only. Open the plugin project folder to restyle it.", systemImage: "lock")
                        .font(.caption).foregroundStyle(.secondary)
                }

                if let result {
                    Label(result, systemImage: "checkmark.circle")
                        .font(.caption).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                }

                if library.styles.isEmpty {
                    ContentUnavailableView("No Styles Installed", systemImage: "paintpalette",
                                           description: Text("Click Download Styles to get the free style pack, or Install from File… if you already downloaded it."))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(library.styles) { style in
                            StyleCard(style: style, pageName: skin.currentTab?.name ?? "page",
                                      enabled: skin.isEditable || needsCustomize,
                                      onPage: { choose(Request(style: style, scope: .page)) },
                                      onAll: { choose(Request(style: style, scope: .allPages)) })
                        }
                    }
                }
            }
            .padding(14)
        }
        .confirmationDialog("Apply to every page?", isPresented: Binding(
            get: { confirmAll != nil }, set: { if !$0 { confirmAll = nil } }),
                            titleVisibility: .visible, presenting: confirmAll) { request in
            Button("Apply \(request.style.title) to all \(skin.tabs.count) pages") { run(request) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You can undo it with ⌘Z.")
        }
        .confirmationDialog("Customize the UI as a skin?", isPresented: Binding(
            get: { customize != nil }, set: { if !$0 { customize = nil } }),
                            titleVisibility: .visible, presenting: customize) { request in
            Button("Customize and apply") { run(request, customizing: true) }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text("The generated UI is copied into the project's skins/ folder, then \(request.style.title) is applied. Builds then use skins/ and ignore ui.json. Your original is kept, not deleted.")
        }
    }

    private func showResult(_ summary: String) {
        result = summary
    }

    private func choose(_ request: Request) {
        if needsCustomize { customize = request; return }
        if request.scope == .allPages { confirmAll = request } else { run(request) }
    }

    private func run(_ request: Request, customizing: Bool = false) {
        model.lastError = nil
        model.statusMessage = nil
        if customizing { model.customizeAndApplyStyle(request.style, scope: request.scope) }
        else { model.applyStyle(request.style, scope: request.scope) }
        result = model.lastError == nil ? model.statusMessage : nil
    }
}

private struct StyleCard: View {
    let style: LibraryStyle
    let pageName: String
    let enabled: Bool
    let onPage: () -> Void
    let onAll: () -> Void
    @State private var preview: NSImage?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.15))
                if let preview {
                    Image(nsImage: preview).resizable().scaledToFill()
                        .frame(height: 84).clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(height: 84)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            .allowsHitTesting(false)
            Text(style.title).font(.callout.weight(.medium)).lineLimit(1)
            HStack(spacing: 6) {
                Button(action: onPage) { Text("This page").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .help("Restyle “\(pageName)” with \(style.title)")
                Button(action: onAll) { Text("All pages").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .help("Restyle every page with \(style.title)")
            }
            .controlSize(.small)
            .disabled(!enabled)
        }
        .task(id: style.id) {
            let url = style.backgroundImage
            preview = await Task.detached(priority: .utility) { NSImage(contentsOf: url) }.value
        }
    }
}

#Preview("Styles", traits: .fixedLayout(width: 420, height: 700)) {
    let model = PreviewSupport.demoModel()
    if let skin = model.skin {
        StylesView(skin: skin).environment(model)
    }
}
