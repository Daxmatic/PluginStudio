import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

/// The Flat themes as styles: Plugin Studio makes the style and its widgets itself, and they apply like a downloaded style.
@MainActor
struct FlatStylesTests {

    private func temporaryLibrary() async throws -> (StyleLibrary, ComponentStore) {
        let root = FileManager.default.temporaryDirectory.appending(path: "flat-\(UUID().uuidString)")
        let styles = root.appending(path: "Styles"), components = root.appending(path: "Components")
        try FileManager.default.createDirectory(at: styles, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: components, withIntermediateDirectories: true)
        #expect(await FlatStyles.ensure(Theme.flat, styles: styles, components: components))
        return (StyleLibrary(root: styles), ComponentStore(root: components))
    }

    @Test func everyFlatThemeBecomesAStyleWithAWidgetOfEveryKind() async throws {
        let (styles, store) = try await temporaryLibrary()
        #expect(styles.styles.map(\.id).sorted() == Theme.flat.map(\.id).sorted())
        for style in styles.styles {
            for kind in FlatStyles.kinds {
                let component = try #require(styles.component(for: kind, in: style, store: store), "\(style.title) \(kind.label)")
                #expect(component.size == FlatStyles.cardSize)
                // The applier recognises the widget as the kind it stands for.
                let data = try Data(contentsOf: component.folder.appending(path: "component.json"))
                let json = try JSONParser.parse(data)
                let definition = try #require(json["definitions"]?.arrayValue?.first?["value"])
                #expect(StyleClassifier.classify(definition)?.kind == kind, "\(style.title) \(kind.label)")
                // Every picture the widget names is in its folder.
                for path in ComponentCapture.imagePaths(in: json) {
                    #expect(FileManager.default.fileExists(atPath: component.folder.appending(path: path).path), "\(path)")
                }
            }
        }
    }

    @Test func aStyleIsMadeOnceUntilTheGeneratorChanges() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "flat-\(UUID().uuidString)")
        let styles = root.appending(path: "Styles"), components = root.appending(path: "Components")
        let theme = Theme.flat[0]
        #expect(await FlatStyles.ensure([theme], styles: styles, components: components))
        #expect(FlatStyles.isCurrent(theme, styles: styles))
        #expect(await FlatStyles.ensure([theme], styles: styles, components: components) == false)
    }

    @Test func theFaderStripHasOneFramePerStepAndMovesUp() throws {
        let theme = Theme.flat[0]
        let strip = try #require(FlatStyles.faderStrip(theme))
        #expect(strip.width == 56 && strip.height == 99 * 96)
    }

    nonisolated private static let arp = URL(filePath: "/Users/dax/Development/projects/audio/mpc-plugins/arp2600")

    /// Each Flat style restyles a real skin and leaves its wiring alone.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: FlatStylesTests.arp.appending(path: "skins/TUI.json").path)))
    func theArpSkinTakesEveryFlatStyle() async throws {
        let (styles, store) = try await temporaryLibrary()
        let model = AppModel(components: store, styles: styles)
        for style in styles.styles {
            model.ensureStyleCombobox(style)
            let folder = FileManager.default.temporaryDirectory.appending(path: "arp-\(UUID().uuidString)")
            try FileManager.default.copyItem(at: Self.arp.appending(path: "skins"), to: folder)
            let skin = try SkinDocument.open(folder)
            skin.params = ParameterTable.discover(near: Self.arp)
            func wiring(_ tab: Int) -> [String] {
                skin.tabs[tab].nodes.filter { $0.depth == 0 && $0.isContainer }
                    .map { "\($0.handle ?? "-")@\(Int($0.rect.minX)),\(Int($0.rect.minY))" }.sorted()
            }
            let before = skin.tabs.indices.map(wiring)
            let report = try StyleApplier.apply(style, toTabs: Array(skin.tabs.indices), in: skin, components: store, library: styles)
            #expect(report.restyled > 0, "\(style.id): \(report.summary)")
            #expect(report.missing.isEmpty, "\(style.id): \(report.summary)")
            #expect(skin.tabs.indices.map(wiring) == before, "\(style.id)")
            for path in ComponentCapture.imagePaths(in: skin.tui) {
                #expect(FileManager.default.fileExists(atPath: skin.folder.appending(path: path).path), "\(style.id) \(path)")
            }
        }
    }
}
