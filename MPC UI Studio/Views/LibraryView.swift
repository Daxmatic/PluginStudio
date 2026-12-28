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
    @State private var knobStyle: KnobStyle = .arc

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
        // Stagger new items so they do not stack exactly.
        let count = skin.currentTab?.nodes.count ?? 0
        options.origin = CGPoint(x: 60 + CGFloat(count % 8) * 28, y: 60 + CGFloat(count % 8) * 28)
        if item.bindsParameter { options.parameter = skin.nextFreeParameter() }
        if let p = options.parameter.flatMap({ skin.params.parameter(at: $0) }), p.isChoice,
           item.segments != nil || item.id == "overlay-menu" || item.id == "combobox-slider" {
            options.fullNames = p.choices
            if case .fits(let labels) = RadioLabelRule.evaluate(choices: p.choices).outcome { options.captions = labels }
        }
        model.insert(item, options: options)
    }
}

// MARK: - Card

struct LibraryCard: View {
    let item: LibraryItem
    let theme: Theme
    let action: () -> Void
    @State private var thumbnail: CGImage?

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: NSColor(
                        red: theme.page.r, green: theme.page.g, blue: theme.page.b, alpha: 1)))
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 2).resizable().interpolation(.high).scaledToFit().padding(10)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(height: 96)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                VStack(spacing: 1) {
                    Text(item.title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(item.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Add \"\(item.title)\" to the page. You can also drag it onto the canvas")
        .task(id: theme) {
            let theme = theme, item = item
            thumbnail = await Task.detached(priority: .utility) { item.preview(theme) }.value
        }
    }
}

// MARK: - Theme picker

struct ThemePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Theme").font(.headline)
            HStack(spacing: 10) {
                ForEach(Theme.all) { base in
                    let selected = model.theme.id == base.id
                    Button {
                        model.theme = base.withAccent(model.theme.accent)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 3) {
                                swatch(base.page); swatch(base.panel); swatch(base.capTop); swatch(base.text); swatch(model.theme.accent)
                            }
                            Text(base.name).font(.callout.weight(.semibold))
                            Text(base.tagline).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? Color.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .help("Use the \(base.name) theme for new widgets")
                }
            }
            Text("Accent").font(.caption).foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(Theme.accentChoices, id: \.name) { choice in
                    Button {
                        model.theme = model.theme.withAccent(choice.colour)
                    } label: {
                        Circle().fill(color(choice.colour)).frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.white.opacity(model.theme.accent == choice.colour ? 0.9 : 0), lineWidth: 2))
                            .overlay(Circle().strokeBorder(.black.opacity(0.25)))
                    }
                    .buttonStyle(.plain)
                    .help(choice.name)
                }
            }
        }
    }

    private func swatch(_ c: RGBA) -> some View {
        Circle().fill(color(c)).frame(width: 14, height: 14).overlay(Circle().strokeBorder(.black.opacity(0.2)))
    }

    private func color(_ c: RGBA) -> Color { Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a) }
}
