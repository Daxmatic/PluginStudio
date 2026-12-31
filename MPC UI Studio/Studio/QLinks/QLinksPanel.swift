//
//  QLinksPanel.swift
//  MPC UI Studio
//
//  The Q-Links page: which parameter each of the 16 hardware knobs edits on the page on screen, and
//  how a smaller controller banks through them (rows or columns).
//

import SwiftUI

struct QLinksPanel: View {
    let skin: SkinDocument
    @AppStorage("qlinksMoveComponents") private var componentsFollow = true

    private var tab: SkinTab? { skin.currentTab }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Q-Links").font(.headline)
                if skin.file.isDesktop {
                    Text("Desktop layouts have no hardware Q-Links.").foregroundStyle(.secondary)
                } else if let tab {
                    content(tab)
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func content(_ tab: SkinTab) -> some View {
        let assignments = skin.qlinkAssignments(for: tab)
        let direction = skin.qlinkDirection(for: tab) ?? .column
        Text("Page “\(tab.name)”. The grid is the 16 knobs as they sit on the MPC, top row first.")
            .font(.caption).foregroundStyle(.secondary)

        if !skin.isEditable {
            Label("Read-only. Customize the UI as a skin to edit Q-Links.", systemImage: "lock")
                .font(.caption).foregroundStyle(.secondary)
        }
        if assignments == nil {
            Label(skin.hasQLinks ? "This page has no Q-Link assignments yet." : "This skin has no Q-Links.json yet.",
                  systemImage: "info.circle")
                .font(.caption).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
        }

        Picker("Groups", selection: Binding(
            get: { direction.isRows },
            set: { rows in
                guard rows != direction.isRows else { return }
                skin.setQLinkDirection(rows ? .rowTopDown : .column, for: tab)
            })) {
            Text("Columns").tag(false)
            Text("Rows").tag(true)
        }
        .pickerStyle(.segmented)
        .disabled(!skin.isEditable)
        .help("Four controls per group, as a column or as a row. The dashed rectangles on the page follow.")

        Picker("Banks", selection: Binding(get: { direction }, set: { skin.setQLinkDirection($0, for: tab) })) {
            ForEach(BankDirection.allCases) { Text($0.label).tag($0) }
        }
        .disabled(!skin.isEditable)
        .help("The order a controller with fewer than 16 knobs steps through the groups")

        QLinkFramesSection(skin: skin, tab: tab, rows: direction.isRows)

        OrganiseButton(skin: skin, rows: direction.isRows)

        MatchTwinsButton(skin: skin)

        GroupColourSection(skin: skin)

        Toggle("Choosing a parameter moves its control beside the knob", isOn: $componentsFollow)
            .disabled(!skin.isEditable)
            .help("Pick a parameter for a Q-Link below and its control moves to the slot next to that knob; what was there trades places with it")

        let values = assignments ?? Array(repeating: -1, count: 16)
        VStack(spacing: 6) {
            ForEach(QLinks.physicalRows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { n in cell(n, value: values[n - 1], tab: tab) }
                }
            }
        }

        HStack {
            Button("Match page layout") { skin.matchQLinksToLayout(for: tab) }
                .help("Put each knob on the control next to it on this page")
            Button("Clear") { skin.clearQLinks(for: tab) }
                .help("Leave every knob on this page unassigned")
        }
        .disabled(!skin.isEditable)
        Text("Program Mode Q-Links (the knobs on the program itself) keep their default order.")
            .font(.caption2).foregroundStyle(.secondary)
    }

    private func cell(_ n: Int, value: Int, tab: SkinTab) -> some View {
        VStack(spacing: 2) {
            Text("Q\(n)").font(.caption2).foregroundStyle(.secondary)
            PopoverMenu {
                Text(value < 0 ? "—" : (skin.params.parameter(at: value)?.name ?? "Parameter \(value)"))
                    .font(.caption).lineLimit(2).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .contentShape(Rectangle())
            } content: { close in
                PopoverMenuItem(title: "None", isChecked: value < 0) { close(); skin.setQLink(n, to: -1, for: tab) }
                Divider().padding(.vertical, 3)
                ForEach(skin.params.parameters) { p in
                    PopoverMenuItem(title: "\(p.index): \(p.name)", isChecked: p.index == value) {
                        close(); skin.assignQLink(n, to: p.index, for: tab, moving: componentsFollow)
                    }
                }
            }
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            .disabled(!skin.isEditable)
            .help("Q-Link \(n): choose the parameter this knob edits")
        }
        .frame(maxWidth: .infinity)
    }
}
