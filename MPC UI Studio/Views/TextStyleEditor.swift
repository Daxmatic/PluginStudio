//
//  TextStyleEditor.swift
//  MPC UI Studio
//
//  Text styling for Labels and value readouts: the MPC's two fonts, every
//  weight it supports, a size control with touch-safe presets, and a colour
//  picker built from the active theme that shows each colour's contrast.
//

import SwiftUI

// MARK: - Theme colour picker

/// Swatches from the theme, each with its contrast ratio against `background`,
/// plus a custom colour well. Failing swatches stay visible but are marked.
struct ThemeColourPicker: View {
    let title: String
    /// Current colour as "AARRGGBB".
    let hex: String
    /// What the text sits on. Nil hides contrast information.
    let background: RGBA?
    let theme: Theme
    let onChange: (String) -> Void

    var body: some View {
        let current = RGBA.fromARGB(hex) ?? RGBA(0xFFFFFF)
        let effective = background.map { current.over($0) } ?? current
        let ratio = background.map { RGBA.contrast(effective, $0) }
        let grade = ratio.map(ContrastGrade.init(ratio:))

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if let ratio, let grade { ContrastBadge(ratio: ratio, grade: grade) }
            }

            FlowLayout(spacing: 8) {
                ForEach(theme.textPalette) { entry in swatch(entry, current: current) }
                ColorPicker("Custom", selection: Binding(
                    get: { color(current) },
                    set: { onChange(ARGB.hex($0)) }), supportsOpacity: true)
                    .labelsHidden()
                    .help("Custom colour")
            }

            if let background, grade == .fail, let best = theme.bestReadable(near: current, on: background) {
                Button {
                    onChange(best.colour.argbString)
                } label: {
                    Label("Use \(best.name) instead (\(String(format: "%.1f", RGBA.contrast(best.colour.over(background), background))):1)",
                          systemImage: "wand.and.stars")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Switch to the nearest theme colour that is readable on this background")
            }
        }
    }

    private func swatch(_ entry: PaletteColour, current: RGBA) -> some View {
        let selected = entry.colour.distance(to: current) < 0.012
        let ratio = background.map { RGBA.contrast(entry.colour.over($0), $0) }
        let passes = ratio.map { $0 >= ContrastGrade.required } ?? true

        return Button { onChange(entry.colour.argbString) } label: {
            VStack(spacing: 2) {
                Circle()
                    .fill(color(entry.colour))
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(.black.opacity(0.25)))
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: selected ? 3 : 0).padding(-3))
                    .overlay {
                        if !passes {
                            Image(systemName: "exclamationmark").font(.system(size: 11, weight: .black))
                                .foregroundStyle(RGBA.contrast(entry.colour, RGBA(0x000000)) > 4 ? .black : .white)
                        }
                    }
                    .opacity(passes ? 1 : 0.55)
                if let ratio {
                    Text(String(format: "%.1f", ratio))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(passes ? Color.secondary : Color.red)
                }
            }
        }
        .buttonStyle(.plain)
        .help("\(entry.name)\(ratio.map { String(format: " — %.1f:1", $0) } ?? "")\(passes ? "" : " (below 4.5:1)")")
    }

    private func color(_ c: RGBA) -> Color { Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a) }
}

struct ContrastBadge: View {
    let ratio: Double
    let grade: ContrastGrade

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: grade.isPassing ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            Text(String(format: "%.1f:1", ratio)).monospacedDigit()
            Text(grade == .excellent ? "Excellent" : grade == .pass ? "Readable" : "Too low")
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(grade.isPassing ? Color.green : Color.red)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background((grade.isPassing ? Color.green : Color.red).opacity(0.14), in: Capsule())
    }
}

// MARK: - Text style editor

struct TextStyleEditor: View {
    @Environment(AppModel.self) private var model
    let skin: SkinDocument
    let node: SceneNode
    let style: JSON

    /// The MPC ships two families; unknown names render as Titillium Web.
    private static let families = ["Titillium Web", "Roboto"]
    private static let weights = ["Thin", "Light", "Regular", "Book", "SemiBold", "Bold", "Black"]
    private static let sizePresets: [Double] = [22, 24, 28, 32, 40, 48]

    private var font: JSON? { style["font"] }
    private var family: String { font?["name"]?.stringValue ?? "Titillium Web" }
    private var styleName: String { font?["style"]?.stringValue ?? "Regular" }
    private var height: Double { font?["height"]?.doubleValue ?? 24 }

    private var isItalic: Bool { styleName.hasSuffix("Italic") }
    private var weight: String {
        if styleName == "Italic" { return "Regular" }
        return isItalic ? String(styleName.dropLast("Italic".count)) : (styleName == "Medium" ? "Regular" : styleName)
    }

    private func setFont(_ key: String, _ value: JSON) {
        skin.setData(at: [.key("textStyle"), .key("font"), .key(key)], value, on: node)
    }

    private func composeStyle(weight: String, italic: Bool) -> String {
        guard italic, weight != "Black" else { return weight }   // the MPC lists no Black Italic
        return weight == "Regular" ? "Italic" : weight + "Italic"
    }

    var body: some View {
        let background = RGBA.fromARGB(skin.currentTab?.backgroundColour) ?? model.theme.page
        let colourHex = style["colour"]?.stringValue ?? "ffffffff"

        VStack(alignment: .leading, spacing: 14) {
            Divider()
            Text("Text").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)

            specimen(background: background, colourHex: colourHex)

            // Font family
            Picker("Font", selection: Binding(get: { family }, set: { setFont("name", .string($0)) })) {
                ForEach(Self.families, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Typeface")

            // Weight and italic
            HStack {
                Picker("Weight", selection: Binding(get: { weight }, set: { setFont("style", .string(composeStyle(weight: $0, italic: isItalic))) })) {
                    ForEach(Self.weights, id: \.self) { Text($0).tag($0) }
                }
                Toggle("Italic", isOn: Binding(get: { isItalic }, set: { setFont("style", .string(composeStyle(weight: weight, italic: $0))) }))
                    .toggleStyle(.checkbox)
                    .disabled(weight == "Black")
                        .help("Slanted text")
            }

            sizeControl

            ThemeColourPicker(title: "Colour", hex: colourHex, background: background, theme: model.theme) {
                skin.setData(at: [.key("textStyle"), .key("colour")], .string($0), on: node)
            }

            HStack {
                Picker("Case", selection: Binding(get: { style["case"]?.stringValue ?? "Original" },
                                                  set: { skin.setData(at: [.key("textStyle"), .key("case")], .string($0), on: node) })) {
                    Text("As typed").tag("Original"); Text("UPPER").tag("Upper Case"); Text("lower").tag("Lower Case")
                }
                        .help("Show the text as typed, in capitals, or in lower case")
            }
            Picker("Align", selection: Binding(get: { alignment(style["justification"]?.stringValue ?? "") },
                                               set: { skin.setData(at: [.key("textStyle"), .key("justification")], .string($0.value), on: node) })) {
                Image(systemName: "text.alignleft").tag(Alignment.left)
                Image(systemName: "text.aligncenter").tag(Alignment.centre)
                Image(systemName: "text.alignright").tag(Alignment.right)
            }
            .pickerStyle(.segmented)
                    .help("Align the text left, centre or right in its box")
        }
    }

    // MARK: Size

    private var sizeControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Size").font(.subheadline.weight(.semibold))
                Spacer()
                Stepper(value: Binding(get: { height }, set: { setFont("height", .double($0)) }), in: 8...120, step: 1) {
                    Text("\(Int(height)) px").monospacedDigit()
                }
                .fixedSize()
            }
            Slider(value: Binding(get: { height }, set: { setFont("height", .double($0.rounded())) }), in: 12...96)
                    .help("Text height in pixels. For stage use, 30 px or more is easiest to read")

            HStack(spacing: 6) {
                ForEach(Self.sizePresets, id: \.self) { size in
                    Button("\(Int(size))") { setFont("height", .double(size)) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(height == size ? .accentColor : nil)
                        .monospacedDigit()
                        .help("Set the text height to \(Int(size)) px")
                }
            }

            if height < SkinLinter.minTextHeight {
                Label("Under 22 px is too small for the touch screen.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                Button("Raise to 22 px") { setFont("height", .double(SkinLinter.minTextHeight)) }
                    .controlSize(.small)
                    .help("Set the text height to the SDK minimum of 22 px")
            }
            // Text taller than its box is clipped on the MPC.
            if node.rect.height < height * 1.2, skin.canMove(node) {
                Label("The box (\(Int(node.rect.height)) px) is shorter than the text needs.", systemImage: "rectangle.compress.vertical")
                    .font(.caption).foregroundStyle(.orange)
                Button("Fit box to text") {
                    var r = node.rect
                    r.size.height = (height * 1.3).rounded(.up)
                    skin.setRect(id: node.id, to: r)
                }
                .controlSize(.small)
                        .help("Make the box tall enough so the text is not clipped")
            }
        }
    }

    // MARK: Specimen

    /// A live sample on the page colour. The MPC's own fonts are not bundled here, so
    /// this approximates their look; size, colour and contrast are exact.
    private func specimen(background: RGBA, colourHex: String) -> some View {
        let colour = RGBA.fromARGB(colourHex) ?? RGBA(0xFFFFFF)
        let shown = min(height, 44)
        let weightValue: Font.Weight = {
            switch weight {
            case "Thin": .thin
            case "Light": .light
            case "SemiBold": .semibold
            case "Bold": .bold
            case "Black": .black
            default: .regular
            }
        }()
        let text = node.data["text"]?.stringValue ?? "Cutoff 4.2 kHz"
        let cased: String = {
            switch style["case"]?.stringValue {
            case "Upper Case": return text.uppercased()
            case "Lower Case": return text.lowercased()
            default: return text
            }
        }()
        return Text(cased)
            .font(.system(size: shown * 0.78, weight: weightValue, design: family == "Roboto" ? .default : .rounded))
            .italic(isItalic)
            .foregroundStyle(Color(.sRGB, red: colour.r, green: colour.g, blue: colour.b, opacity: colour.a))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color(.sRGB, red: background.r, green: background.g, blue: background.b), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            .overlay(alignment: .bottomTrailing) {
                Text("on page colour").font(.system(size: 9)).foregroundStyle(.secondary).padding(5)
            }
    }

    // MARK: Alignment

    private enum Alignment: Hashable {
        case left, centre, right
        var value: String {
            switch self {
            case .left: "left verticallyCentred"
            case .centre: "horizontallyCentred verticallyCentred"
            case .right: "right verticallyCentred"
            }
        }
    }

    private func alignment(_ text: String) -> Alignment {
        text.contains("left") ? .left : text.contains("right") ? .right : .centre
    }
}
