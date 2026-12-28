//
//  StyleInstallerTests.swift
//  MPC UI StudioTests
//
//  Installing a style pack from a folder or zip into a temporary library folder.
//

import Foundation
import Testing
@testable import MPC_UI_Studio

@Suite("Style installer")
struct StyleInstallerTests {

    @Test("A pack one folder down installs its styles and widgets")
    func installsNestedPack() async throws {
        let work = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let pack = work.appending(path: "download/PluginStudio-Styles")
        try Self.makePack(at: pack, styles: ["neon": "Neon Tube", "rack": "Brushed Rack"], components: ["c1", "c2", "c3"])
        let library = work.appending(path: "library")

        let result = try await StyleInstaller.install(from: work.appending(path: "download"), into: library)
        #expect(result.styles == ["Brushed Rack", "Neon Tube"])
        #expect(result.components == 3)
        #expect(FileManager.default.fileExists(atPath: library.appending(path: "Styles/rack/background.png").path))
        #expect(FileManager.default.fileExists(atPath: library.appending(path: "Components/c2/component.json").path))
    }

    @Test("Installing again replaces a style and keeps the others")
    func replacesSameID() async throws {
        let work = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let library = work.appending(path: "library")
        try Self.makePack(at: library, styles: ["mine": "My Own", "neon": "Old Neon"], components: ["c1"])
        let pack = work.appending(path: "pack")
        try Self.makePack(at: pack, styles: ["neon": "Neon Tube"], components: ["c1"])

        _ = try await StyleInstaller.install(from: pack, into: library)
        let neon = try String(contentsOf: library.appending(path: "Styles/neon/style.json"), encoding: .utf8)
        #expect(neon.contains("Neon Tube"))
        #expect(FileManager.default.fileExists(atPath: library.appending(path: "Styles/mine/style.json").path))
    }

    @Test("A zip of the pack installs")
    func installsZip() async throws {
        let work = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let pack = work.appending(path: "PluginStudio-Styles")
        try Self.makePack(at: pack, styles: ["tape": "Reel Tape"], components: ["c1"])
        let zip = work.appending(path: "PluginStudio-Styles-1.1.zip")
        let ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", pack.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()

        let result = try await StyleInstaller.install(from: zip, into: work.appending(path: "library"))
        #expect(result.styles == ["Reel Tape"])
    }

    @Test("A repository clone without widgets is refused, and nothing is copied")
    func refusesStylesWithoutWidgets() async throws {
        let work = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let pack = work.appending(path: "clone")
        try Self.makePack(at: pack, styles: ["neon": "Neon Tube"], components: [])
        let library = work.appending(path: "library")

        await #expect(throws: StyleInstaller.InstallError.noWidgets) {
            try await StyleInstaller.install(from: pack, into: library)
        }
        #expect(!FileManager.default.fileExists(atPath: library.path))
    }

    @Test("A folder that is not a pack is refused")
    func refusesOtherFolders() async throws {
        let work = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        await #expect(throws: StyleInstaller.InstallError.notAPack) {
            try await StyleInstaller.install(from: work, into: work.appending(path: "library"))
        }
    }

    @Test("A symbolic link inside the pack stops the install")
    func refusesLinks() async throws {
        let work = try Self.tempFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let pack = work.appending(path: "pack")
        try Self.makePack(at: pack, styles: ["neon": "Neon Tube"], components: ["c1"])
        try FileManager.default.createSymbolicLink(at: pack.appending(path: "Components/c1/assets/escape"),
                                                   withDestinationURL: URL(filePath: "/etc"))
        let library = work.appending(path: "library")

        await #expect(throws: StyleInstaller.InstallError.unsafe("escape")) {
            try await StyleInstaller.install(from: pack, into: library)
        }
        #expect(!FileManager.default.fileExists(atPath: library.path))
    }

    @Test("The release's pack zip is found among its assets")
    func findsReleaseAsset() throws {
        let json = """
        {"tag_name": "v1.1", "assets": [
          {"name": "contact-sheet.png", "browser_download_url": "https://github.com/x/y/releases/download/v1.1/contact-sheet.png"},
          {"name": "Source.zip", "browser_download_url": "https://github.com/x/y/releases/download/v1.1/Source.zip"},
          {"name": "PluginStudio-Styles-1.1.zip", "browser_download_url": "https://github.com/x/y/releases/download/v1.1/PluginStudio-Styles-1.1.zip"}
        ]}
        """
        let asset = try #require(StyleInstaller.packAsset(inRelease: Data(json.utf8)))
        #expect(asset.name == "PluginStudio-Styles-1.1.zip")
        #expect(StyleInstaller.packAsset(inRelease: Data(#"{"assets": []}"#.utf8)) == nil)
    }

    // MARK: Fixtures

    static func tempFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "style-installer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Styles/<id>/style.json + background.png and Components/<id>/component.json + assets/.
    static func makePack(at root: URL, styles: [String: String], components: [String]) throws {
        let fm = FileManager.default
        for (id, title) in styles {
            let folder = root.appending(path: "Styles/\(id)")
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(#"{"title": "\#(title)", "background": "background.png"}"#.utf8).write(to: folder.appending(path: "style.json"))
            try Data([0x89, 0x50, 0x4E, 0x47]).write(to: folder.appending(path: "background.png"))
        }
        for id in components {
            let folder = root.appending(path: "Components/\(id)")
            try fm.createDirectory(at: folder.appending(path: "assets"), withIntermediateDirectories: true)
            try Data(#"{"name": "\#(id)"}"#.utf8).write(to: folder.appending(path: "component.json"))
        }
    }
}
