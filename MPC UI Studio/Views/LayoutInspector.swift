//
//  LayoutInspector.swift
//  MPC UI Studio
//
//  The desktop layout editor's inspector.
//

import AppKit
import SwiftUI

// MARK: - Inspector

struct LayoutInspector: View {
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
