//
//  ComponentBrowser.swift
//  MPC UI Studio
//
//  My Components in a window of its own: kinds and styles down the left, large pictures on the right.
//  One click on a picture puts the component on the page and closes the window.
//

import SwiftUI

struct ComponentBrowser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let skin: SkinDocument
    @Binding var filter: ComponentFilter

    private var store: ComponentStore { model.components }

    var body: some View {
        let groups = store.groupedByKind
        HStack(spacing: 0) {
            BrowserSidebar(kinds: filter.kinds(in: groups), styles: filter.styles(in: groups),
                           kind: $filter.kind, style: $filter.style)
                .frame(width: 230)
            Divider()
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    TextField("Search names", text: $filter.query, prompt: Text("Search all components"))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                    Spacer()
                    Text(heading).foregroundStyle(.secondary)
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                .padding(16)
                Divider()
                results(groups)
            }
        }
        .frame(minWidth: 900, idealWidth: 1120, minHeight: 600, idealHeight: 780)
    }

    /// What is shown, in words: "Knobs in Flat Navy".
    private var heading: String {
        switch (filter.kind, filter.style) {
        case let (kind?, style?): "\(kind) in \(style)"
        case let (kind?, nil): kind
        case let (nil, style?): style
        case (nil, nil): "Everything"
        }
    }

    @ViewBuilder
    private func results(_ groups: [(kind: String, items: [SavedComponent])]) -> some View {
        // With a kind or a style chosen, one grid (each card says its style and kind); headings per kind only for everything.
        let found = filter.sections(in: groups, everythingWhenInactive: true)
        let sections = filter.kind == nil && filter.style == nil ? found : found.isEmpty ? [] : [(heading: heading, items: found.flatMap(\.items))]
        if sections.isEmpty {
            ContentUnavailableView.search(text: filter.query)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24, pinnedViews: .sectionHeaders) {
                    ForEach(sections, id: \.heading) { section in
                        Section {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16)], spacing: 16) {
                                ForEach(section.items) { component in
                                    ComponentBrowserCard(component: component, theme: model.theme, enabled: skin.isEditable) {
                                        insert(component)
                                    }
                                }
                            }
                        } header: {
                            Text("\(section.heading) · \(section.items.count)")
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                                .background(.background)
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    private func insert(_ component: SavedComponent) {
        model.insert(component)
        dismiss()
    }
}

/// The kinds and styles to choose from, each with how many components it has. Clicking the chosen one again,
/// or "All", clears it.
private struct BrowserSidebar: View {
    let kinds: [(name: String, count: Int)]
    let styles: [(name: String, count: Int)]
    @Binding var kind: String?
    @Binding var style: String?

    var body: some View {
        List {
            Section("Kind") {
                SidebarChoice(title: "All kinds", count: nil, isOn: kind == nil) { kind = nil }
                ForEach(kinds, id: \.name) { option in
                    SidebarChoice(title: option.name, count: option.count, isOn: kind == option.name) {
                        kind = kind == option.name ? nil : option.name
                    }
                }
            }
            Section("Style") {
                SidebarChoice(title: "All styles", count: nil, isOn: style == nil) { style = nil }
                ForEach(styles, id: \.name) { option in
                    SidebarChoice(title: option.name, count: option.count, isOn: style == option.name) {
                        style = style == option.name ? nil : option.name
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}

private struct SidebarChoice: View {
    let title: String
    let count: Int?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).fontWeight(isOn ? .semibold : .regular)
                Spacer()
                if let count { Text(count, format: .number).foregroundStyle(.secondary).monospacedDigit() }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(isOn ? RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.22)) : nil)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

#Preview("Component browser", traits: .fixedLayout(width: 1120, height: 760)) {
    @Previewable @State var filter = ComponentFilter(kind: "Knobs")
    let model = PreviewSupport.demoModel()
    if let skin = model.skin {
        ComponentBrowser(skin: skin, filter: $filter).environment(model)
    }
}
