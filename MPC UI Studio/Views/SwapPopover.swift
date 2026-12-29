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
    @State private var category: LibraryCategory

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
        _category = State(initialValue: initial)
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

            if source == .studio {
                Picker("Category", selection: $category) {
                    ForEach(LibraryCategory.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                        .help("Filter the library by kind of widget")
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    switch source {
                    case .studio:
                        ForEach(ComponentLibrary.items(in: category)) { item in
                            LibraryCard(item: item, theme: model.theme) {
                                if everywhere { model.swapEverywhere(node, with: item) }
                                else if allPages { model.swapAllPages(like: node, with: item, matchSize: matchSize) }
                                else if batch.count > 1 { model.swapAll(batch, with: item, matchSize: matchSize) }
                                else { model.swap(node, with: item, matchSize: matchSize) }
                                dismiss()
                            }
                        }
                    case .mine:
                        ForEach(model.components.components) { component in
                            SavedComponentCard(component: component, store: model.components, theme: model.theme) {
                                if everywhere { model.swapEverywhere(node, with: component) }
                                else if allPages { model.swapAllPages(like: node, with: component, matchSize: matchSize) }
                                else if batch.count > 1 { model.swapAll(batch, with: component, matchSize: matchSize) }
                                else { model.swap(node, with: component, matchSize: matchSize) }
                                dismiss()
                            }
                        }
                    }
                }
                if source == .mine, model.components.components.isEmpty {
                    Text("Nothing saved yet. Save widgets from the Library tab first.")
                        .font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                }
            }
            .frame(width: 400, height: 340)
        }
        .padding(14)
    }
}
