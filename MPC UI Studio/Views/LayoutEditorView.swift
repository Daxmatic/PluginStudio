//
//  LayoutEditorView.swift
//  MPC UI Studio
//
//  Editor for ui.json: the SDK's 4 × 4 control grid per page.  Slots sit at
//  the MPC's real positions, so what you see is the generated layout.
//

import AppKit
import SwiftUI

struct LayoutEditorView: View {
    @Environment(AppModel.self) private var model
    let layout: LayoutDocument

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 250)
                .background(.background.secondary.opacity(0.5))
            Divider()
            VStack(spacing: 0) {
                LayoutGrid(layout: layout)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .underPageBackgroundColor))
                HStack {
                    if let page = layout.page { Text("\(page.name) — 4 × 4 slots · \(layout.qlinkGroupsByRow ? "Q-Link groups are rows" : "Q-Link groups are columns")").foregroundStyle(.secondary) }
                    Spacer()
                    if layout.isDirty { Label("Unsaved", systemImage: "circle.fill").foregroundStyle(.orange) }
                }
                .font(.caption)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.bar)
            }
            Divider()
            LayoutInspector(layout: layout)
                .frame(width: 340)
                .background(.background.secondary.opacity(0.5))
        }
        .toolbar {
            ToolbarItemGroup {
                Button { try? layout.save(); model.statusMessage = "Saved ui.json" } label: { Label("Save ui.json", systemImage: "square.and.arrow.down") }
                    .help("Save ui.json")
                    .disabled(!layout.isDirty)
                Button { layout.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.disabled(!layout.canUndo)
                    .help("Undo the last change (⌘Z)")
                Button { layout.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }.disabled(!layout.canRedo)
                    .help("Redo the change you undid (⇧⌘Z)")
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Pages").font(.headline)
                        Spacer()
                        Button { layout.addPage(named: "Page \(layout.pages.count + 1)") } label: { Image(systemName: "plus") }
                            .buttonStyle(.borderless).disabled(layout.pages.count >= 32)
                                .help("Add a page (up to 32)")
                    }
                    ForEach(layout.pages) { page in pageRow(page) }
                }

                Divider()
                stylePanel
                Divider()
                problems
            }
            .padding(12)
        }
    }

    private func pageRow(_ page: LayoutPage) -> some View {
        let selected = page.index == layout.currentPage
        return HStack(spacing: 8) {
            Text("F\(page.index + 1)").font(.system(.caption2, design: .monospaced).weight(.bold))
                .padding(.horizontal, 5).padding(.vertical, 2).background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            Text(page.name).lineLimit(1)
            Spacer()
            Text("\(page.controls.filter { $0.widget != .empty }.count)/16").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(selected ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onTapGesture { layout.currentPage = page.index; layout.selectedSlot = nil }
            .help("Show this page. Right-click to move or delete it")
        .contextMenu {
            Button("Move up") { layout.movePage(page.index, by: -1) }.disabled(page.index == 0)
            Button("Move down") { layout.movePage(page.index, by: 1) }.disabled(page.index == layout.pages.count - 1)
            Divider()
            Button("Delete page", role: .destructive) { layout.removePage(page.index) }.disabled(layout.pages.count <= 1)
        }
    }

    private var stylePanel: some View {
        let style = layout.style
        return VStack(alignment: .leading, spacing: 8) {
            Text("Style").font(.headline)
            colour("Background", style.background, key: "background")
            colour("Accent", style.accent, key: "accent")
            ThemeColourPicker(title: "Text", hex: style.text, background: rgba(style.background), theme: model.theme) {
                layout.setStyle("text", hex: $0)
            }
            ThemeColourPicker(title: "Names", hex: style.muted, background: rgba(style.background), theme: model.theme) {
                layout.setStyle("muted", hex: $0)
            }
            Picker("Q-Link groups", selection: Binding(get: { layout.qlinkGroupsByRow }, set: { layout.setQLinkGroups(rows: $0) })) {
                Text("Columns").tag(false); Text("Rows").tag(true)
            }
            .pickerStyle(.segmented)
                    .help("Group the Q-Links by column or by row")
            LabeledContent("Kit") { Text(layout.kitDescription).foregroundStyle(.secondary) }
                .font(.callout)
            let ratio = RGBA.contrast(rgba(style.muted), rgba(style.background))
            if ratio < 4.5 {
                Label(String(format: "Names have %.1f:1 contrast; text needs 4.5:1.", ratio), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func colour(_ title: String, _ hex: String, key: String) -> some View {
        ColorPicker(title, selection: Binding(get: { ARGB.color(hex) }, set: { layout.setStyle(key, hex: ARGB.hex($0)) }), supportsOpacity: false)
    }

    private func rgba(_ hex: String) -> RGBA {
        guard hex.count == 8, let v = UInt32(hex, radix: 16) else { return RGBA(0x000000) }
        return RGBA(v & 0xFFFFFF)
    }

    private var problems: some View {
        let list = layout.radioProblems()
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Radio buttons").font(.headline)
                Spacer()
                if list.isEmpty { Label("All clear", systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(.green) }
            }
            if layout.params.isEmpty {
                Text("No params.json found, so choice labels cannot be checked. Build the plugin first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(list) { problem in
                Button {
                    layout.currentPage = problem.page
                    layout.selectedSlot = problem.slot
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("“\(problem.param)”").font(.callout.weight(.semibold))
                        Text(problem.reason).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                            .help("Go to the slot with this problem")
            }
        }
    }
}

// MARK: - Grid

private struct LayoutGrid: View {
    let layout: LayoutDocument

    private static let columnX: [CGFloat] = [23, 343, 663, 983]
    private static let rowY: [CGFloat] = [45, 196, 346, 497]
    private static let slotSize = CGSize(width: 278, height: 107)

    var body: some View {
        let style = layout.style
        GeometryReader { proxy in
            let scale = min(proxy.size.width / MPCScreen.tabArea.width, proxy.size.height / MPCScreen.tabArea.height)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(ARGB.color(style.background))
                    .frame(width: MPCScreen.tabArea.width * scale, height: MPCScreen.tabArea.height * scale)
                    .shadow(color: .black.opacity(0.35), radius: 12, y: 5)

                qlinkGroups(scale: scale)

                if let page = layout.page {
                    ForEach(0..<LayoutDocument.slotCount, id: \.self) { slot in
                        let row = slot / 4, col = slot % 4
                        LayoutCell(layout: layout, page: page, slot: slot, scale: scale)
                            .frame(width: Self.slotSize.width * scale, height: Self.slotSize.height * scale)
                            .offset(x: Self.columnX[col] * scale, y: Self.rowY[row] * scale)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
    }

    /// The rectangles the MPC draws around each Q-Link group of four.
    private func qlinkGroups(scale: CGFloat) -> some View {
        let byRow = layout.qlinkGroupsByRow
        return ZStack(alignment: .topLeading) {
            ForEach(0..<4, id: \.self) { i in
                let rect = byRow
                    ? CGRect(x: 13, y: Self.rowY[i] - 10, width: 1254, height: 127)
                    : CGRect(x: Self.columnX[i] - 10, y: 35, width: 298, height: 579)
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.orange.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                    .frame(width: rect.width * scale, height: rect.height * scale)
                    .offset(x: rect.minX * scale, y: rect.minY * scale)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Cell

private struct LayoutCell: View {
    let layout: LayoutDocument
    let page: LayoutPage
    let slot: Int
    let scale: CGFloat

    var body: some View {
        let control = page.controls[slot]
        let style = layout.style
        let selected = layout.selectedSlot == slot
        let problem = layout.radioProblem(for: control, page: page.index, slot: slot)
        let accent = ARGB.color(style.accent)

        ZStack {
            RoundedRectangle(cornerRadius: 10 * scale)
                .fill(control.widget == .empty ? Color.white.opacity(0.03) : Color.white.opacity(0.07))
            if control.widget == .empty {
                RoundedRectangle(cornerRadius: 10 * scale)
                    .strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                Image(systemName: "plus").font(.system(size: 22 * scale)).foregroundStyle(.white.opacity(0.35))
            } else {
                content(control, style: style, accent: accent)
            }
            if problem != nil {
                RoundedRectangle(cornerRadius: 10 * scale).strokeBorder(Color.red, lineWidth: 2)
                VStack { HStack { Spacer(); Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }; Spacer() }.padding(6)
            }
            RoundedRectangle(cornerRadius: 10 * scale)
                .strokeBorder(Color.accentColor, lineWidth: selected ? 3 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { layout.selectedSlot = slot }
        .draggable("slot:\(slot)")
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first, text.hasPrefix("slot:"), let from = Int(text.dropFirst(5)) else { return false }
            layout.swapSlots(page: page.index, from, slot)
            return true
        }
    }

    @ViewBuilder
    private func content(_ control: LayoutControl, style: LayoutDocument.Style, accent: Color) -> some View {
        let text = ARGB.color(style.text), muted = ARGB.color(style.muted)
        let size = max(9, 20 * scale)
        VStack(spacing: 2 * scale) {
            Text(control.widget == .text ? control.text.uppercased() : control.param.uppercased())
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(control.widget == .text ? text : muted)
                .lineLimit(1)
            switch control.widget {
            case .knob:
                Canvas { ctx, canvas in
                    let r = min(canvas.width, canvas.height) / 2 - 4
                    let c = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                    let track = Path { $0.addArc(center: c, radius: r, startAngle: .degrees(135), endAngle: .degrees(405), clockwise: false) }
                    let value = Path { $0.addArc(center: c, radius: r, startAngle: .degrees(135), endAngle: .degrees(135 + 270 * 0.62), clockwise: false) }
                    ctx.stroke(track, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: max(3, r * 0.18), lineCap: .round))
                    ctx.stroke(value, with: .color(accent), style: StrokeStyle(lineWidth: max(3, r * 0.18), lineCap: .round))
                }
                .frame(height: 52 * scale)
                if control.overlay == "menu" {
                    Text("MENU").font(.system(size: max(8, 14 * scale), weight: .bold)).foregroundStyle(muted)
                }
            case .fader, .slider:
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.16)).frame(height: 8 * scale)
                    Capsule().fill(accent).frame(width: 90 * scale, height: 8 * scale)
                }
                .padding(.horizontal, 18 * scale)
            case .switch:
                switchPreview(control, accent: accent, text: text)
            default:
                EmptyView()
            }
        }
        .padding(6 * scale)
    }

    /// Segment buttons for choice parameters (captions are the plugin's own choice labels),
    /// or a toggle for a bool.
    @ViewBuilder
    private func switchPreview(_ control: LayoutControl, accent: Color, text: Color) -> some View {
        if let p = layout.params.parameter(named: control.param), p.isChoice {
            let labels = p.choices.prefix(4)
            HStack(spacing: 2) {
                ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                    Text(label)
                        .font(.system(size: max(8, 18 * scale), weight: .bold))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(i == 0 ? Color.black.opacity(0.85) : text)
                        .frame(maxWidth: .infinity, minHeight: 34 * scale)
                        .background(i == 0 ? accent : Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5 * scale))
                }
            }
            .padding(.horizontal, 10 * scale)
        } else {
            Capsule().fill(accent).frame(width: 70 * scale, height: 30 * scale)
                .overlay(Circle().fill(.white).frame(width: 22 * scale).offset(x: 18 * scale))
        }
    }
}

// MARK: - Inspector

private struct LayoutInspector: View {
    let layout: LayoutDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let page = layout.page {
                    pageSection(page)
                    if let slot = layout.selectedSlot {
                        controlSection(page: page, slot: slot)
                    } else {
                        Text("Select a slot to edit it. Drag a slot onto another to swap them.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)
        }
    }

    private func pageSection(_ page: LayoutPage) -> some View {
        SectionBox("Page") {
            LabeledContent("Tab name") {
                TextField("Name", text: Binding(get: { page.name }, set: { layout.renamePage(page.index, to: $0) }))
                    .textFieldStyle(.roundedBorder)
            }
            if page.name.count > 8 {
                Label("Keep tab names to 8 characters or fewer.", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
            if page.artCount > 0 || !page.background.isEmpty {
                Text("\(page.artCount) picture\(page.artCount == 1 ? "" : "s")\(page.background.isEmpty ? "" : " · background \(page.background)") — kept as is.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func controlSection(page: LayoutPage, slot: Int) -> some View {
        let control = page.controls[slot]
        let update: (LayoutControl) -> Void = { layout.setControl($0, page: page.index, slot: slot) }

        SectionBox("Slot \(slot + 1) · row \(slot / 4 + 1), column \(slot % 4 + 1)") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)], spacing: 6) {
                ForEach(LayoutWidget.allCases) { widget in
                    Button {
                        var next = control
                        next.widget = widget
                        if widget == .text, next.text.isEmpty { next.text = "Heading" }
                        update(next)
                    } label: {
                        VStack(spacing: 3) { Image(systemName: widget.symbol); Text(widget.title).font(.caption2) }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(control.widget == widget ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.1),
                                        in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                                            .help("Use a \(widget.title) in this slot")
                }
            }
        }

        if control.widget.needsParameter {
            SectionBox("Parameter") {
                if layout.params.isEmpty {
                    TextField("Parameter name", text: Binding(get: { control.param }, set: { var c = control; c.param = $0; update(c) }))
                        .textFieldStyle(.roundedBorder)
                    Text("No params.json found; type the name exactly as the plugin reports it.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Picker("Parameter", selection: Binding(get: { control.param }, set: { var c = control; c.param = $0; update(c) })) {
                        if layout.params.parameter(named: control.param) == nil { Text(control.param.isEmpty ? "Choose…" : control.param).tag(control.param) }
                        ForEach(layout.params.parameters) { p in
                            Text("\(p.name)\(p.unit.isEmpty ? "" : " (\(p.unit))")").tag(p.name)
                        }
                    }
                    .labelsHidden()
                    if let p = layout.params.parameter(named: control.param) { parameterFacts(p) }
                }
            }
        }

        if control.widget == .text {
            SectionBox("Heading") {
                TextField("Text", text: Binding(get: { control.text }, set: { var c = control; c.text = $0; update(c) }))
                    .textFieldStyle(.roundedBorder)
            }
        }

        if control.widget == .knob || control.widget == .switch {
            SectionBox("Double-tap opens") {
                Picker("Overlay", selection: Binding(get: { control.overlay ?? (control.widget == .switch ? "menu" : "knob") },
                                                     set: { var c = control; c.overlay = $0; update(c) })) {
                    Text("Knob editor").tag("knob"); Text("Menu list").tag("menu")
                }
                .pickerStyle(.segmented).labelsHidden()
                        .help("What opens when you double-tap this control: a knob editor or a list of choices")
            }
        }

        if control.widget == .knob || control.widget == .fader {
            SectionBox("Polarity") {
                Picker("Polarity", selection: Binding(get: { control.polarity ?? "auto" }, set: { var c = control; c.polarity = $0 == "auto" ? nil : $0; update(c) })) {
                    Text("Auto").tag("auto"); Text("Unipolar").tag("unipolar"); Text("Bipolar").tag("bipolar")
                }
                .pickerStyle(.segmented).labelsHidden()
                        .help("Unipolar runs from the left, bipolar from the centre. Auto lets the SDK decide")
            }
        }

        if let problem = layout.radioProblem(for: control, page: page.index, slot: slot) { radioCard(problem, page: page.index, slot: slot) }
        else if control.widget == .switch, let p = layout.params.parameter(named: control.param), p.isChoice {
            Label("Radio captions fit: \(p.choices.joined(separator: " · "))", systemImage: "checkmark.circle").font(.callout).foregroundStyle(.green)
        }

        if control.visibleWhen != nil {
            Label("Has a visibleWhen condition (kept as is).", systemImage: "eye").font(.caption).foregroundStyle(.secondary)
        }

        Button(role: .destructive) { update(.empty); layout.selectedSlot = nil } label: { Label("Clear slot", systemImage: "trash") }
            .disabled(control.widget == .empty)
                .help("Remove this control from the slot")
    }

    private func parameterFacts(_ p: PluginParameter) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(p.kind == .unknown ? "parameter" : p.kind.rawValue)\(p.unit.isEmpty ? "" : " · \(p.unit)")")
            if p.isChoice { Text(p.choices.joined(separator: " · ")) }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    /// Explains the rule and offers the one-click fix.
    private func radioCard(_ problem: LayoutDocument.RadioProblem, page: Int, slot: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Too long for radio buttons", systemImage: "exclamationmark.triangle.fill").font(.callout.weight(.semibold)).foregroundStyle(.red)
            Text("Radio labels may be at most three characters so every button stays large and readable. \(problem.reason.prefix(1).uppercased() + problem.reason.dropFirst()).")
                .font(.caption)
            if let labels = problem.suggestedLabels {
                Text("Either rename the choices in the plugin code to  \(labels.joined(separator: " · "))  (the data wheel then shows the same short names), or:")
                    .font(.caption)
            }
            Button { layout.convertToKnobWithMenu(page: page, slot: slot) } label: {
                Label("Use a knob with a menu overlay", systemImage: "dial.medium")
            }
            .buttonStyle(.borderedProminent)
                    .help("Replace the radio buttons with a knob that opens a menu listing every option in full")
            Text("A double-tap then lists every option in full.").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}
