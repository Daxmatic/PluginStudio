//
//  RootView.swift
//  MPC UI Studio
//
//  The navigation shell: Setup, Agent, Studio, Build and MIDI.
//

import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(AppSection.allCases, selection: $model.section) { section in
                Label(section.rawValue, systemImage: section.symbol)
                    .badge(badge(for: section))
                    .tag(section)
                    .help(section.help)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
            .safeAreaInset(edge: .bottom) { ToolchainSummary() }
        } detail: {
            switch model.section {
            case .setup: SetupView()
            case .agent: AgentView()
            case .studio: StudioView()
            case .build: BuildView()
            case .midi: MIDIView()
            }
        }
        .disclosureGroupStyle(.clickable)
        .alert("Something went wrong", isPresented: Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } })
        ) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }

    private func badge(for section: AppSection) -> Text? {
        switch section {
        case .setup: model.toolchain.isReadyForBuilding ? nil : Text("!")
        case .studio: model.skin?.isDirty == true ? Text("●") : nil
        case .midi: model.controllers.isDirty ? Text("●") : nil
        default: nil
        }
    }
}

/// A compact toolchain health indicator at the foot of the sidebar.
private struct ToolchainSummary: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tc = model.toolchain
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 6) {
                Circle()
                    .fill(model.isReadyForAgent ? Color.green : (tc.isReadyForBuilding ? Color.yellow : Color.red))
                    .frame(width: 8, height: 8)
                Text(model.isReadyForAgent ? "Toolchain ready"
                     : (tc.isReadyForBuilding ? (model.agent.settings.engine == .api ? "API key missing" : "Agent CLI missing") : "Setup needed"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }
}

/// Shown on screens that need a working toolchain.
struct SetupRequiredView: View {
    @Environment(AppModel.self) private var model
    let feature: String

    var body: some View {
        ContentUnavailableView {
            Label("Finish setup first", systemImage: "gearshape.2")
        } description: {
            Text("\(feature) needs the SDKs, python3 and Zig to be configured and verified.")
        } actions: {
            Button("Open Setup") { model.section = .setup }
                .help("Go to Setup to fix the toolchain")
                .buttonStyle(.borderedProminent)
        }
    }
}
