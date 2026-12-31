//
//  BuildTargetsRow.swift
//  MPC UI Studio
//
//  What the Build step compiles for: the standalone MPCs (both kinds, or only the 64-bit or 32-bit ones) and,
//  optionally, the MPC desktop software (every computer, or only this Mac). Fewer targets build faster.
//

import SwiftUI

struct BuildTargetsRow: View {
    @Bindable var runner: BuildRunner

    var body: some View {
        HStack(spacing: 16) {
            Picker("Standalone MPC", selection: $runner.mpcTarget) {
                ForEach(BuildRunner.MPCTarget.allCases) { target in
                    Text(target.title).tag(target)
                }
            }
            .fixedSize()
            .help(runner.mpcTarget.models)

            Toggle("Desktop software", isOn: $runner.desktop)
                .toggleStyle(.checkbox)
                .help("Also build the version for the MPC software on a computer")

            if runner.desktop {
                Picker("For", selection: $runner.desktopPlatforms) {
                    ForEach(BuildRunner.DesktopPlatforms.allCases) { platforms in
                        Text(platforms.title).tag(platforms)
                    }
                }
                .fixedSize()
                .help("macOS and Windows builds four libraries; this Mac only builds one")
            }
            Spacer()
        }
        .disabled(runner.isRunning)
    }
}
