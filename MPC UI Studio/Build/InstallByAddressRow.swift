//
//  InstallByAddressRow.swift
//  MPC UI Studio
//
//  Install on an MPC by its address, with the SDK installer (mpc_remote.py), for when Find MPCs does not list it.
//

import SwiftUI

struct InstallByAddressRow: View {
    @Bindable var runner: BuildRunner
    let canInstall: Bool
    let listDrives: (String) -> Void
    let install: (BuildRunner.MPCDevice) -> Void

    var body: some View {
        let target = runner.installTarget
        HStack {
            TextField("MPC address", text: $runner.installAddress,
                      prompt: Text(target.isEmpty ? "e.g. 192.168.1.40 or mpc-live-iii.local" : target))
                .textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                .help("The MPC's address or name on the network. Empty: the address of the SSH login below")
            TextField("Drive", text: $runner.installDrive, prompt: Text("internal storage"))
                .textFieldStyle(.roundedBorder).frame(maxWidth: 160)
                .help("The drive to install on: its name, mount point or number as Drives… lists them. Empty: the internal storage")
            Button("Drives…") { listDrives(target) }
                .disabled(runner.isInstalling || target.isEmpty)
                .help("List the MPC's drives in the install log")
            Button("Install…") { install(BuildRunner.MPCDevice(id: target, name: target, address: target)) }
                .disabled(runner.isInstalling || !canInstall || target.isEmpty)
                .help(canInstall
                      ? "Install with the SDK installer: it replaces the plugin's folder whole and checks every file arrived. You will be asked to confirm"
                      : "Build the plugin first")
        }
    }
}
