//
//  StyleInstaller.swift
//  MPC UI Studio
//
//  Installs a style pack without Terminal: the same files tools/export_library.py --install copies.
//  A pack is a folder (or a .zip of one) that holds
//
//      Styles/<id>/style.json + background.png      the colours and page background of each style
//      Components/<uuid>/component.json + assets/   its widgets, which appear in My Components
//
//  at its top or up to three folders down (a release zip has them in PluginStudio-Styles/). Each style
//  and widget replaces the one with the same folder name, so installing a newer pack updates it.
//  The latest pack can be downloaded from the Plugin Studio Styles releases on GitHub.
//

import Foundation

nonisolated enum StyleInstaller {

    static let repository = "Daxmatic/PluginStudio-Styles"
    static let releasesPage = URL(string: "https://github.com/\(repository)/releases")!

    struct Result: Equatable, Sendable {
        /// Titles of the styles installed, sorted.
        var styles: [String]
        var components: Int

        var summary: String {
            "Installed \(styles.count) style\(styles.count == 1 ? "" : "s") (\(components) widgets): \(styles.joined(separator: ", "))"
        }
    }

    enum InstallError: LocalizedError, Equatable {
        case notAPack
        case noWidgets
        case unsafe(String)
        case unzip(String)
        case noRelease
        case download(String)

        var errorDescription: String? {
            switch self {
            case .notAPack:
                "That isn't a style pack: no Styles folder with style.json files was found in it."
            case .noWidgets:
                "This folder has the styles but not their widgets (the Components folder). Download the style pack zip from the Plugin Studio Styles releases instead."
            case .unsafe(let name):
                "The pack contains “\(name)”, a link or name that is not allowed in a style pack. Nothing was installed."
            case .unzip(let detail):
                "The zip file could not be opened: \(detail)"
            case .noRelease:
                "There is no style pack to download yet. Check the Plugin Studio Styles releases page later."
            case .download(let detail):
                "The download failed: \(detail)"
            }
        }
    }

    // MARK: Install

    /// Install the pack in `source` (a folder or a .zip) into `root` (Application Support/Plugin Studio).
    @concurrent
    static func install(from source: URL, into root: URL) async throws -> Result {
        let fm = FileManager.default
        var folder = source
        var unpacked: URL?
        defer { if let unpacked { try? fm.removeItem(at: unpacked) } }
        if source.pathExtension.lowercased() == "zip" {
            let temp = fm.temporaryDirectory.appending(path: "plugin-studio-styles-\(UUID().uuidString)", directoryHint: .isDirectory)
            try unzip(source, into: temp)
            unpacked = temp
            folder = temp
        }
        guard let pack = packRoot(in: folder) else { throw InstallError.notAPack }

        let styleFolders = children(of: pack.appending(path: "Styles")).filter {
            fm.fileExists(atPath: $0.appending(path: "style.json").path) && fm.fileExists(atPath: $0.appending(path: "background.png").path)
        }
        let componentFolders = children(of: pack.appending(path: "Components")).filter {
            fm.fileExists(atPath: $0.appending(path: "component.json").path)
        }
        guard !styleFolders.isEmpty else { throw InstallError.notAPack }
        guard !componentFolders.isEmpty else { throw InstallError.noWidgets }
        for item in styleFolders + componentFolders {
            if let problem = unsafeItem(in: item) { throw InstallError.unsafe(problem) }
        }

        // Everything is checked before anything is copied, so a bad pack leaves the library as it was.
        for (items, sub) in [(styleFolders, "Styles"), (componentFolders, "Components")] {
            let destination = root.appending(path: sub, directoryHint: .isDirectory)
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            for item in items {
                let target = destination.appending(path: item.lastPathComponent, directoryHint: .isDirectory)
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.copyItem(at: item, to: target)
            }
        }

        let titles = styleFolders.map { folder -> String in
            let json = (try? Data(contentsOf: folder.appending(path: "style.json"))).flatMap { try? JSONParser.parse($0) }
            return json?["title"]?.stringValue ?? folder.lastPathComponent
        }
        return Result(styles: titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, components: componentFolders.count)
    }

    /// The folder that holds Styles/ (with at least one style.json): `folder` itself or up to three levels down.
    static func packRoot(in folder: URL, depth: Int = 3) -> URL? {
        let styles = folder.appending(path: "Styles", directoryHint: .isDirectory)
        if children(of: styles).contains(where: { FileManager.default.fileExists(atPath: $0.appending(path: "style.json").path) }) {
            return folder
        }
        guard depth > 0 else { return nil }
        for child in children(of: folder) where child.lastPathComponent != "__MACOSX" {
            if let found = packRoot(in: child, depth: depth - 1) { return found }
        }
        return nil
    }

    /// Sub-folders, without hidden ones, sorted by name.
    private static func children(of folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// A folder name a pack may use, and no symbolic links anywhere inside (a link could point out of the library).
    private static func unsafeItem(in folder: URL) -> String? {
        let name = folder.lastPathComponent
        guard name.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil else { return name }
        let keys: [URLResourceKey] = [.isSymbolicLinkKey]
        if (try? folder.resourceValues(forKeys: Set(keys)).isSymbolicLink) == true { return name }
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)
        while let item = walker?.nextObject() as? URL {
            if (try? item.resourceValues(forKeys: Set(keys)).isSymbolicLink) == true { return item.lastPathComponent }
        }
        return nil
    }

    private static func unzip(_ zip: URL, into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, folder.path]
        let errors = Pipe()
        process.standardError = errors
        do { try process.run() } catch { throw InstallError.unzip(error.localizedDescription) }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw InstallError.unzip(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: Download

    /// The style pack zip of the latest Plugin Studio Styles release, downloaded to a temporary file.
    @concurrent
    static func downloadLatest(session: URLSession = .shared) async throws -> URL {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PluginStudio", forHTTPHeaderField: "User-Agent")
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await session.data(for: request) } catch { throw InstallError.download(error.localizedDescription) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw InstallError.noRelease }
        guard status == 200 else { throw InstallError.download("GitHub answered with status \(status).") }
        guard let asset = packAsset(inRelease: data) else { throw InstallError.noRelease }

        let downloaded: URL
        do { (downloaded, _) = try await session.download(from: asset.url) } catch { throw InstallError.download(error.localizedDescription) }
        let target = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)-\(asset.name)")
        do { try FileManager.default.moveItem(at: downloaded, to: target) } catch { throw InstallError.download(error.localizedDescription) }
        return target
    }

    /// The release's style pack: the first .zip asset whose name mentions "Styles".
    static func packAsset(inRelease data: Data) -> (name: String, url: URL)? {
        guard let json = try? JSONParser.parse(data) else { return nil }
        for asset in json["assets"]?.arrayValue ?? [] {
            guard let name = asset["name"]?.stringValue, name.lowercased().hasSuffix(".zip"),
                  name.localizedCaseInsensitiveContains("styles"),
                  let link = asset["browser_download_url"]?.stringValue, let url = URL(string: link),
                  url.scheme == "https" else { continue }
            return (name, url)
        }
        return nil
    }
}
