//
//  StylePackActions.swift
//  MPC UI Studio
//
//  Get styles without Terminal: download the latest pack, install one from a file, or show the folder.
//

import SwiftUI
import UniformTypeIdentifiers

struct StylePackActions: View {
    @Environment(AppModel.self) private var model
    /// Called with the summary after a pack was installed.
    let onInstalled: (String) -> Void

    @State private var isDownloading = false
    @State private var isImporting = false

    var body: some View {
        HStack(spacing: 8) {
            Button("Download Styles", systemImage: "arrow.down.circle", action: download)
                .help("Download and install the latest style pack from the Plugin Studio Styles releases")
                .disabled(isDownloading)
            Button("Install from File…", systemImage: "folder.badge.plus", action: chooseFile)
                .help("Install a style pack zip or folder you downloaded")
            Button("Show in Finder", systemImage: "folder", action: model.showStylesInFinder)
                .labelStyle(.iconOnly)
                .help("Show the folder the styles are kept in")
            if isDownloading {
                ProgressView().controlSize(.small)
            }
        }
        .controlSize(.small)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.zip, .folder], onCompletion: install)
    }

    private func download() {
        isDownloading = true
        Task {
            if let result = await model.downloadLatestStyles() { onInstalled(result.summary) }
            isDownloading = false
        }
    }

    private func chooseFile() {
        isImporting = true
    }

    private func install(_ picked: Result<URL, any Error>) {
        switch picked {
        case .success(let url):
            Task {
                if let result = await model.installStyles(from: url) { onInstalled(result.summary) }
            }
        case .failure(let error):
            model.lastError = error.localizedDescription
        }
    }
}
