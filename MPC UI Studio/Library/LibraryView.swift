//
//  LibraryView.swift
//  MPC UI Studio
//
//  The component library: our own designs in two themes, generated on demand.
//  Click an item to add it, or drag it onto the canvas.
//

import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument

    @State private var category: LibraryCategory

    init(skin: SkinDocument, initialCategory: LibraryCategory = .knobs) {
        self.skin = skin
        _category = State(initialValue: initialCategory)
    }
    @State private var captions = ["Sin", "Saw", "Sqr", "Pul"]
    @State private var bipolar = false
    @State private var knobSize = 96
    @State private var knobStyle: KnobStyle = .flat
    @State private var pieceTitle = ""
    @State private var pieceSubtitle = ""
    @State private var tabNames = "A, B"
    @State private var litTab = 0

    private enum Source: String, CaseIterable { case studio = "Studio", styles = "Styles", mine = "My Components" }
    @State private var source: Source = .studio

    var body: some View {
        VStack(spacing: 0) {
            ChipPicker(options: Source.allCases.map { ($0, $0.rawValue) }, selection: $source)
            .padding([.horizontal, .top], 14)
                .help("Switch between the Studio library and your saved components")

            switch source {
            case .mine: MyComponentsView(skin: skin)
            case .styles: StylesView(skin: skin)
            case .studio: studioLibrary
            }
        }
    }

    private var studioLibrary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ThemePicker()

                Picker("Category", selection: $category) {
                    ForEach(LibraryCategory.allCases) { Image(systemName: $0.symbol).help($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(category.rawValue).font(.headline)

                if category == .knobs || category == .overlays { knobOptions }
                if category == .overlays {
                    Text("These open the MPC's full-screen editors. Use the menu version for choices that don't fit three characters, or when there are more than four.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if category == .buttons { captionEditor }
                if category == .panels { pieceOptions }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 10)], spacing: 10) {
                    ForEach(ComponentLibrary.items(in: category)) { item in
                        LibraryCard(item: item, theme: model.theme) { add(item) }
                            .draggable(item.id)
                    }
                }
            }
            .padding(14)
        }
        .disabled(!skin.isEditable)
    }

    private var knobOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if category == .overlays {
                LabeledContent("Knob style") {
                    Picker("Knob style", selection: $knobStyle) {
                        ForEach(KnobStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().frame(maxWidth: 160)
                        .help("Look of the knob artwork")
                }
            }
            Toggle("Bipolar (fills from the centre)", isOn: $bipolar)
                .help("Fill the knob arc from the centre instead of the left. Use it for pan and other centred values")
            LabeledContent("Size") {
                Picker("Size", selection: $knobSize) {
                    Text("64").tag(64); Text("96").tag(96); Text("128").tag(128); Text("160").tag(160)
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 200)
                    .help("Knob size in pixels")
            }
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    /// The tab names, from the comma-separated field.
    private var tabs: [String] {
        let names = tabNames.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return Array(names.prefix(4))
    }

    /// Texts for the header bar, tab bar and section panel.
    private var pieceOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Title", text: $pieceTitle, prompt: Text(skin.folder.deletingLastPathComponent().lastPathComponent))
                .help("The header bar's name, or a section panel's title (empty: no title)")
            TextField("Subtitle", text: $pieceSubtitle, prompt: Text("Header bar only, optional"))
                .help("A short line on the right of the header bar")
            TextField("Tabs", text: $tabNames, prompt: Text("A, B"))
                .help("The tab bar's names, separated by commas: two to four")
            Picker("Lit tab", selection: $litTab) {
                ForEach(Array(tabs.enumerated()), id: \.offset) { i, name in Text(name).tag(i) }
            }
            .help("The tab of this page. Put the tab bar on each page of the pair with its own tab lit")
            Text("The header and tab bar go in the strip above the Q-Link slots. A section panel snaps behind the 2 × 2 slots nearest to where you drop it, its title in the gap above.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .textFieldStyle(.roundedBorder)
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    /// Radio captions: at most three characters each, enforced as you type.
    private var captionEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Radio captions").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(captions.indices, id: \.self) { i in
                    TextField("", text: Binding(
                        get: { captions[i] },
                        set: { captions[i] = String($0.prefix(RadioLabelRule.maxLength)) }))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.center)
                        .font(.system(.body, design: .rounded).weight(.bold))
                        .frame(width: 52)
                }
            }
            Text("Three characters at most, so every button stays large and readable. For longer names or five or more options, use a knob with a menu overlay.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func add(_ item: LibraryItem) {
        var options = LibraryOptions()
        options.bipolar = bipolar
        options.knobSize = knobSize
        options.knobStyle = knobStyle
        options.captions = captions
        options.title = pieceTitle.isEmpty && item.id == "header-bar"
            ? skin.folder.deletingLastPathComponent().lastPathComponent : pieceTitle
        options.subtitle = pieceSubtitle
        options.tabs = tabs
        options.litTab = min(litTab, max(tabs.count - 1, 0))
        // Stagger new items so they do not stack exactly.
        let count = skin.currentTab?.nodes.count ?? 0
        options.origin = CGPoint(x: 60 + CGFloat(count % 8) * 28, y: 60 + CGFloat(count % 8) * 28)
        if item.bindsParameter { options.bindFreeParameters(for: item, in: skin) }
        if let p = options.parameter.flatMap({ skin.params.parameter(at: $0) }), p.isChoice,
           item.segments != nil || item.id == "overlay-menu" || item.id == "combobox-slider" {
            options.fullNames = p.choices
            if case .fits(let labels) = RadioLabelRule.evaluate(choices: p.choices).outcome { options.captions = labels }
        }
        model.insert(item, options: options)
    }
}
