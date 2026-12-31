//
//  SwapPopover.swift
//  MPC UI Studio
//
//  Replace a widget (or several, or every use of a shared one) with a library item or saved component.
//

import SwiftUI

struct SwapPopover: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    /// Swap the widget inside its shared component, so every use of the component changes.
    var everywhere = false
    /// More than one component: swap all of them at once.
    var batch: [SceneNode] = []
    let dismiss: () -> Void

    private enum Source: String, CaseIterable { case studio = "Studio", mine = "My Components" }
    @State private var source: Source = .studio
    @State private var matchSize = true
    /// Swap every component like this one on every page, not just the selection.
    @State private var allPages = false
    /// The one open group, by name: a library category or a kind of saved component. Empty: all folded.
    @State private var openGroup: String?
    private let initialCategory: LibraryCategory

    init(skin: SkinDocument, node: SceneNode, everywhere: Bool = false, batch: [SceneNode] = [], dismiss: @escaping () -> Void) {
        self.skin = skin
        self.node = node
        self.everywhere = everywhere
        self.batch = batch
        self.dismiss = dismiss
        let initial: LibraryCategory = switch node.category {
        case .knob: .knobs
        case .slider: .faders
        case .button: .buttons
        case .label: .text
        case .overlay: .overlays
        default: .panels
        }
        initialCategory = initial
    }

    private var swappableTop: Bool { node.depth == 0 && !node.isImported }

    private var allPagesToggle: some View {
        Toggle(isOn: $allPages) {
            Text("Every component like this on all \(skin.tabs.count) pages")
        }
        .disabled(skin.tabs.count < 2)
        .help("Also swap the components of the same kind on every other page. One undo step covers all of them")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if everywhere {
                let uses = model.uses(ofSharedDefinition: node.sharedDefinition ?? "")
                Text("Swap “\(node.name)” everywhere").font(.headline)
                Label("Changes all \(uses) use\(uses == 1 ? "" : "s") of “\(node.sharedDefinition ?? "")”. Each keeps its own parameter. You can undo this.",
                      systemImage: "link")
                    .font(.caption).foregroundStyle(.orange)
            } else if batch.count > 1 {
                Text("Swap \(batch.count) components with…").font(.headline)
                Text("Each keeps its position and its parameters, is fitted to its old area and then to its slot. One undo step.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Fit to the old size", isOn: $matchSize)
                allPagesToggle
            } else {
                Text("Swap “\(node.name)” with…").font(.headline)
                Text("Keeps the position and the parameter binding.").font(.caption).foregroundStyle(.secondary)
                Toggle(isOn: $matchSize) {
                    Text("Fit to the old size (\(Int(node.rect.width)) × \(Int(node.rect.height)))")
                }
                .help("Scales the new component, artwork included, to the largest size that fits where the old one was. Components built from shared definitions keep their own size.")
                if swappableTop { allPagesToggle }
            }
            ChipPicker(options: Source.allCases.map { ($0, $0.rawValue) }, selection: $source)
                    .help("Choose widgets from the Studio library or from your saved components")

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    switch source {
                    case .studio:
                        ForEach(LibraryCategory.allCases) { category in
                            let items = ComponentLibrary.items(in: category)
                            if !items.isEmpty {
                                let isOpen = openResolved(first: initialCategory.rawValue) == category.rawValue
                                FoldHeader(title: category.rawValue, count: items.count, isOpen: isOpen) { toggle(category.rawValue, isOpen) }
                                if isOpen {
                                    grid {
                                        ForEach(items) { item in
                                            LibraryCard(item: item, theme: model.theme) { swap(with: item) }
                                        }
                                    }
                                }
                            }
                        }
                    case .mine:
                        let groups = model.components.groupedByKind
                        ForEach(groups, id: \.kind) { group in
                            let isOpen = openResolved(first: groups.first?.kind) == group.kind
                            FoldHeader(title: group.kind, count: group.items.count, isOpen: isOpen) { toggle(group.kind, isOpen) }
                            if isOpen {
                                grid {
                                    ForEach(group.items) { component in
                                        SavedComponentCard(component: component, store: model.components, theme: model.theme) { swap(with: component) }
                                    }
                                }
                            }
                        }
                        if groups.isEmpty {
                            Text("Nothing saved yet. Save widgets from the Library tab first.")
                                .font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                        }
                    }
                }
            }
            .frame(width: 400, height: 340)
        }
        .padding(14)
    }

    // MARK: Helpers

    private func grid<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) { content() }
    }

    /// The open group: your choice, else `first`. An empty choice means everything is folded.
    private func openResolved(first: String?) -> String? {
        if let openGroup { return openGroup.isEmpty ? nil : openGroup }
        return first
    }

    private func toggle(_ name: String, _ isOpen: Bool) {
        withAnimation(.easeInOut(duration: 0.15)) { openGroup = isOpen ? "" : name }
    }

    private func swap(with item: LibraryItem) {
        if everywhere { model.swapEverywhere(node, with: item) }
        else if allPages { model.swapAllPages(like: node, with: item, matchSize: matchSize) }
        else if batch.count > 1 { model.swapAll(batch, with: item, matchSize: matchSize) }
        else { model.swap(node, with: item, matchSize: matchSize) }
        dismiss()
    }

    private func swap(with component: SavedComponent) {
        if everywhere { model.swapEverywhere(node, with: component) }
        else if allPages { model.swapAllPages(like: node, with: component, matchSize: matchSize) }
        else if batch.count > 1 { model.swapAll(batch, with: component, matchSize: matchSize) }
        else { model.swap(node, with: component, matchSize: matchSize) }
        dismiss()
    }
}
