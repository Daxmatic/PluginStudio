//
//  SetupView.swift
//  MPC UI Studio
//
//  The mandatory setup screen: SDK folders, skills, python3, Zig, the claude
//  CLI and the projects folder.  Each row is verified for real.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var tc = model.toolchain
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(tc)

                VStack(spacing: 12) {
                    ToolRow(item: .builderSDK, path: $tc.builderSDKPath, kind: .folder,
                            hint: "The mpc-plugin-builder-sdk folder (contains AGENTS.md and tools/).")
                    ToolRow(item: .mpcSDK, path: $tc.mpcSDKPath, kind: .folder,
                            hint: "The mpc-sdk folder: file formats, models and the wider MPC ecosystem.")
                    ToolRow(item: .skills, path: $tc.devSkillPath, kind: .folder,
                            hint: "Optional. Folder containing the mpc-plugin-dev SKILL.md. Leave it empty to work from the SDKs alone; when set, the agent must follow it.") {
                        if !tc.skillNames.isEmpty { SkillChips(names: tc.skillNames) }
                    }
                    ToolRow(item: .python, path: $tc.pythonPath, kind: .file,
                            hint: "The python3 that runs the SDK build, test and preview tools. Previews need Pillow.") {
                        PillowFix()
                    }
                    ToolRow(item: .zig, path: $tc.zigPath, kind: .file,
                            hint: "Zig cross-compiles the plugin for the MPC's arm64 and arm32 processors.")
                    ToolRow(item: .claude, path: $tc.claudePath, kind: .file,
                            hint: "The Claude CLI engine. Not needed when the agent runs on the Anthropic API below.")
                    ToolRow(item: .projects, path: $tc.projectsPath, kind: .folder,
                            hint: "Where new plugin projects are created. Never inside an SDK repository.")
                }

                YourMPCSection()

                ManufacturerSection()

                AgentEngineSection()

                AgentInstructionsSection()
            }
            .padding(28)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Setup")
    }

    @ViewBuilder
    private func header(_ tc: ToolchainConfig) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Toolchain")
                    .font(.largeTitle.bold())
                Text(tc.isReadyForBuilding
                     ? "Everything needed to build plugins is verified."
                     : "The agent follows both SDKs, and the mpc-plugin-dev skill when you set one. Everything except the skill and the Claude CLI must pass.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await tc.validateAll() }
            } label: {
                Label("Re-check all", systemImage: "arrow.clockwise")
                    .help("Check every tool and folder again")
            }
            .buttonStyle(.borderedProminent)
            .disabled(ToolchainItem.allCases.contains { tc.state($0).isChecking })
        }
    }
}

#Preview("Setup", traits: .fixedLayout(width: 960, height: 1500)) {
    SetupView()
        .environment(PreviewSupport.demoModel())
}
