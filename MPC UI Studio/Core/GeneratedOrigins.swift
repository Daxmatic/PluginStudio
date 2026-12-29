//
//  GeneratedOrigins.swift
//  MPC UI Studio
//
//  Remembers which Library item drew which pictures in a skin, and how it was set up, so the widgets
//  Plugin Studio made can be drawn again in another theme. Kept in Application Support, one file per skin
//  folder, so nothing extra lands inside the skin.
//

import Foundation

/// How one generated widget was made.
nonisolated struct GeneratedOrigin: Codable, Equatable, Sendable {
    var item: String
    var bipolar: Bool
    var frames: Int
    var knobSize: Int
    var knobStyle: String
    var captions: [String]
    var fullNames: [String]

    init(item: String, options: LibraryOptions) {
        self.item = item
        bipolar = options.bipolar
        frames = options.frames
        knobSize = options.knobSize
        knobStyle = options.knobStyle.rawValue
        captions = options.captions
        fullNames = options.fullNames
    }

    /// `options` with this widget's own setup put back (position and parameter stay as they are).
    func applied(to options: LibraryOptions) -> LibraryOptions {
        var result = options
        result.bipolar = bipolar
        result.frames = frames
        result.knobSize = knobSize
        result.knobStyle = KnobStyle(rawValue: knobStyle) ?? .arc
        result.captions = captions
        if !fullNames.isEmpty { result.fullNames = fullNames }
        return result
    }
}

/// The origins in one skin, found again by the picture files a widget uses.
nonisolated final class GeneratedOrigins {
    private let file: URL
    private var byPath: [String: GeneratedOrigin]

    init(folder: URL, root: URL = AppSupport.directory.appending(path: "Origins", directoryHint: .isDirectory)) {
        // FNV-1a of the folder's path: a stable, filename-safe name.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in folder.standardizedFileURL.path.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        file = root.appending(path: String(hash, radix: 16) + ".json")
        byPath = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: GeneratedOrigin].self, from: $0) } ?? [:]
    }

    /// Note that these pictures were drawn by `origin`.
    func record(_ origin: GeneratedOrigin, forPaths paths: some Sequence<String>) {
        var changed = false
        for path in paths where byPath[path] != origin { byPath[path] = origin; changed = true }
        guard changed else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(byPath).write(to: file, options: .atomic)
    }

    /// The origin of the first of `paths` that was generated here.
    func origin(forPaths paths: [String]) -> GeneratedOrigin? {
        paths.lazy.compactMap { self.byPath[$0] }.first
    }
}
