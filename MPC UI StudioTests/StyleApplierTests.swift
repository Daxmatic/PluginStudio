import Foundation
import CoreGraphics
import ImageIO
import Testing
@testable import MPC_UI_Studio

/// Applying a style changes the look and nothing else: same parameters, same places, one undo step.
/// These use the exported style library and two real skins on this machine, and skip when they are absent.
@MainActor
struct StyleApplierTests {

    // nonisolated: the .enabled(if:) traits are evaluated outside the main actor.
    nonisolated private static let project = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/AllUIStuff")
    nonisolated private static let generated = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/FuzzNull/build/NULL - VST - FuzzNull/Plugin Skins")
    nonisolated private static let have = FileManager.default.fileExists(atPath: project.appending(path: "library/Styles/walnut").path)
        && FileManager.default.fileExists(atPath: generated.path)

    private func copy(_ source: URL) throws -> URL {
        let target = FileManager.default.temporaryDirectory.appending(path: "style-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }

    private func library() -> (StyleLibrary, ComponentStore) {
        (StyleLibrary(root: Self.project.appending(path: "library/Styles")),
         ComponentStore(root: Self.project.appending(path: "library/Components")))
    }

    /// What each slot reads, in order: the wiring that must not change.
    private func wiring(_ skin: SkinDocument, tab: Int) -> [String] {
        skin.tabs[tab].nodes.filter { $0.depth == 0 && $0.isContainer }
            .map { "\($0.handle ?? "-")@\(Int($0.rect.minX)),\(Int($0.rect.minY))" }.sorted()
    }

    @Test(.enabled(if: StyleApplierTests.have))
    func aGeneratedSkinKeepsItsWiringAndUndoRestoresIt() throws {
        let skin = try SkinDocument.open(try copy(Self.generated))
        let (styles, store) = library()
        let style = try #require(styles.styles.first { $0.id == "walnut" })
        let before = wiring(skin, tab: 0)
        let original = skin.tui
        #expect(before.count == 3)

        let report = try StyleApplier.apply(style, toTabs: [0], in: skin, components: store, library: styles)

        #expect(report.restyled == 3)
        #expect(wiring(skin, tab: 0) == before)
        let types = Set(skin.tabs[0].nodes.filter { $0.depth == 0 }.map(\.type))
        #expect(types.allSatisfy { $0.hasPrefix("walnut") })
        #expect(skin.tabs[0].backgroundColour == style.backgroundARGB)
        #expect(skin.tabs[0].backgroundImage == style.skinBackgroundPath)
        for path in ComponentCapture.imagePaths(in: skin.tui) {
            #expect(FileManager.default.fileExists(atPath: skin.folder.appending(path: path).path), "\(path)")
        }

        skin.undo()
        #expect(skin.tui == original)
    }

    nonisolated private static let arp = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/arp2600")

    @Test(.enabled(if: StyleApplierTests.have && FileManager.default.fileExists(atPath: StyleApplierTests.arp.appending(path: "skins/TUI.json").path)))
    func theArpSkinTakesEveryStyle() throws {
        let (styles, store) = library()
        for style in styles.styles {
            let skin = try SkinDocument.open(try copy(Self.arp.appending(path: "skins")))
            skin.params = ParameterTable.discover(near: Self.arp)
            let before = skin.tabs.indices.map { wiring(skin, tab: $0) }
            let report = try StyleApplier.apply(style, toTabs: Array(skin.tabs.indices), in: skin, components: store, library: styles)
            #expect(report.restyled > 0, "\(style.id): \(report.summary)")
            #expect(report.missing.isEmpty, "\(style.id)")
            #expect(skin.tabs.indices.map { wiring(skin, tab: $0) } == before, "\(style.id)")
        }
    }

    /// The same path as the buttons in the Styles panel: open the project, apply to the page on screen.
    @Test(.enabled(if: StyleApplierTests.have && FileManager.default.fileExists(atPath: StyleApplierTests.arp.appending(path: "skins/TUI.json").path)))
    func applyingFromTheModelOnARealProject() async throws {
        // The model makes each style's Combobox when it applies a style, so work on a copy of the library.
        let libraryCopy = try copy(Self.project.appending(path: "library"))
        let styles = StyleLibrary(root: libraryCopy.appending(path: "Styles"))
        let store = ComponentStore(root: libraryCopy.appending(path: "Components"))
        let model = AppModel(components: store, styles: styles)
        let folder = FileManager.default.temporaryDirectory.appending(path: "arp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.arp.appending(path: "skins"), to: folder.appending(path: "skins"))
        model.openProject(folder)
        let skin = try #require(model.skin)
        print("OPENED editable=\(skin.isEditable) tabs=\(skin.tabs.count) file=\(skin.file) err=\(model.lastError ?? "-") status=\(model.statusMessage ?? "-")")
        let style = try #require(styles.styles.first { $0.id == "aurora" })
        let before = skin.tui
        await model.applyStyle(style, scope: .page)?.value
        print("APPLIED err=\(model.lastError ?? "-") status=\(model.statusMessage ?? "-")")
        #expect(model.lastError == nil)
        #expect(skin.tui != before)
    }

    /// Exactly what the app does at launch: the default stores in Application Support, a whole project folder.
    @Test(.enabled(if: StyleApplierTests.have && FileManager.default.fileExists(atPath: StyleApplierTests.arp.appending(path: "skins/TUI.json").path)))
    func theDefaultStoresApplyToAWholeProjectFolder() async throws {
        let model = AppModel()
        print("DEFAULT styles=\(model.styles.styles.count) components=\(model.components.components.count)")
        let folder = FileManager.default.temporaryDirectory.appending(path: "arpfull-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for item in ["plugin.json", "ui.json", "skins", "build/params.json"] {
            let target = folder.appending(path: item)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: Self.arp.appending(path: item), to: target)
        }
        model.openProject(folder)
        let skin = try #require(model.skin)
        print("OPENED editable=\(skin.isEditable) source=\(model.uiSource) tabs=\(skin.tabs.count) err=\(model.lastError ?? "-")")
        let style = try #require(model.styles.styles.first { $0.id == "aurora" })
        let before = skin.tui
        await model.applyStyle(style, scope: .page)?.value
        print("APPLIED err=\(model.lastError ?? "-") status=\(model.statusMessage ?? "-")")
        #expect(model.lastError == nil)
        #expect(skin.tui != before)
    }

    @Test(.enabled(if: StyleApplierTests.have))
    func aWholeHandWrittenSkinIsRestyledPageByPage() throws {
        let skin = try SkinDocument.open(try copy(Self.project.appending(path: "skins")))
        skin.params = ParameterTable.load(Self.project.appending(path: "build/params.json")) ?? ParameterTable()
        let (styles, store) = library()
        let before = skin.tabs.indices.map { wiring(skin, tab: $0) }

        for id in ["aurora", "tr808", "pedal"] {
            let style = try #require(styles.styles.first { $0.id == id })
            let report = try StyleApplier.apply(style, toTabs: Array(skin.tabs.indices), in: skin, components: store, library: styles)
            #expect(report.pages == skin.tabs.count)
            #expect(report.missing.isEmpty)
            // Same parameters in the same places on every page, whatever the style.
            #expect(skin.tabs.indices.map { wiring(skin, tab: $0) } == before, "after \(id)")
            // Button captions are the parameter's own, and no stray caption is left behind.
            let osc = skin.tabs[1].nodes.filter { $0.depth == 0 && $0.type.hasSuffix("radio4") }
            #expect(osc.count == 2)
            let captions = skin.tabs[1].nodes.filter { $0.depth == 0 && $0.type == "Label" && $0.data["text"] != nil }
            #expect(captions.allSatisfy { !($0.data["text"]?.stringValue ?? "").isEmpty })
            for path in ComponentCapture.imagePaths(in: skin.tui) {
                #expect(FileManager.default.fileExists(atPath: skin.folder.appending(path: path).path), "\(id): \(path)")
            }
        }
    }
}

/// The SDK's MPE page has its own artwork: a style must tint it, so the page looks the same with MPE off and on.
@MainActor
struct MPEArtworkStyleTests {
    nonisolated private static let drum = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/MPC Vintage Drum")
    nonisolated private static let have = FileManager.default.fileExists(atPath: drum.appending(path: "build").path)
        && FileManager.default.fileExists(atPath: "/Users/dax/Development/projects/audio/mpc-plugins/AllUIStuff/library/Styles/walnut")

    @Test func tintKeepsShapeAndTransparencyAndTakesThePalette() throws {
        // 2x1: a dark grey opaque pixel and a saturated red one, then a transparent one.
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var px: [UInt8] = [50, 50, 54, 255,  211, 17, 69, 255,  0, 0, 0, 0]
        let ctx = try #require(px.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: 3, height: 1, bitsPerComponent: 8, bytesPerRow: 12, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        })
        let image = try #require(ctx.makeImage())
        let out = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest)

        let palette = ArtworkTint.Palette(fill: "3a1c0a", accent: "ffe9b8", ink: "ffe9b8")
        let tinted = try #require(ArtworkTint.tinted(out as Data, palette: palette))
        let src = try #require(CGImageSourceCreateWithData(tinted as CFData, nil))
        let result = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        #expect(result.width == 3 && result.height == 1)
        var back = [UInt8](repeating: 0, count: 12)
        back.withUnsafeMutableBytes {
            let c = CGContext(data: $0.baseAddress, width: 3, height: 1, bitsPerComponent: 8, bytesPerRow: 12, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(result, in: CGRect(x: 0, y: 0, width: 3, height: 1))
        }
        #expect(back[3] == 255 && back[7] == 255 && back[11] == 0)       // alpha kept
        #expect(back[0] > back[2])                                        // the grey became warm brown, not grey
        #expect(back[4] > 150 && back[5] > 100)                           // the red accent became the cream heading colour
    }

    @Test(.enabled(if: MPEArtworkStyleTests.have))
    func applyingAStyleToTheMPEPageTintsItsArtwork() throws {
        let built = try #require(PluginProject(root: Self.drum).generatedSkinFolder)
        let target = FileManager.default.temporaryDirectory.appending(path: "mpe-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: built, to: target)
        let skin = try SkinDocument.open(target)
        skin.params = ParameterTable.discover(near: Self.drum)
        let root = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/AllUIStuff/library")
        let styles = StyleLibrary(root: root.appending(path: "Styles"))
        let style = try #require(styles.styles.first { $0.id == "walnut" })
        let mpeTab = try #require(skin.tabs.firstIndex { $0.name == "MPE" })

        try StyleApplier.apply(style, toTabs: [mpeTab], in: skin, components: ComponentStore(root: root.appending(path: "Components")), library: styles)

        let paths = ComponentCapture.imagePaths(in: skin.tui)
        let mpe = paths.filter { ($0 as NSString).lastPathComponent.hasPrefix("mpe_") }
        #expect(!mpe.isEmpty)
        for path in mpe {
            #expect(path.hasPrefix("studio/styles/walnut/mpe/"), "\(path)")
            #expect(FileManager.default.fileExists(atPath: skin.folder.appending(path: path).path), "\(path)")
        }
        // Cleanup trashes the now unused originals beside TUI.json; keep them aside like the app does.
        let originals = FileManager.default.temporaryDirectory.appending(path: "mpe-originals-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
        for name in try FileManager.default.contentsOfDirectory(atPath: target.path) where name.hasPrefix("mpe_") {
            try FileManager.default.moveItem(at: target.appending(path: name), to: originals.appending(path: name))
        }
        // A second style re-tints from the originals and leaves nothing pointing at the first.
        let other = try #require(styles.styles.first { $0.id != "walnut" })
        try StyleApplier.apply(other, toTabs: [mpeTab], in: skin, components: ComponentStore(root: root.appending(path: "Components")),
                               library: styles, mpeOriginals: originals)
        let again = ComponentCapture.imagePaths(in: skin.tui).filter { ($0 as NSString).lastPathComponent.hasPrefix("mpe_") }
        #expect(!again.isEmpty)
        #expect(again.allSatisfy { $0.hasPrefix("studio/styles/\(other.id)/mpe/") })
        for path in again {
            let name = (path as NSString).lastPathComponent
            let expected = ArtworkTint.tinted(try Data(contentsOf: originals.appending(path: name)), palette: StyleApplier.mpePalette(other))
            #expect(try Data(contentsOf: skin.folder.appending(path: path)) == expected, "\(name) is not tinted from the original")
        }
        // The widgets' focus outlines follow the style too.
        let defs = skin.tui["pageData"]?["componentDefinitions"]?["localComponentDefinitions"]?.arrayValue ?? []
        let outline = "ff" + (other.focusColour ?? other.heading)
        for def in defs where def["key"]?.stringValue?.hasPrefix("mpe") == true {
            let text = JSONWriter.string(def)
            #expect(!text.contains("ffffa928") || outline == "ffffa928", "\(def["key"]?.stringValue ?? "")")
        }
    }
}
