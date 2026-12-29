//
//  TestSkins.swift
//  MPC UI StudioTests
//
//  A skin project the tests build themselves, shaped like a real plugin's: a touch skin with a knob, a toggle and an
//  overlay (which carries the duplicate "version" keys the MPC's parser expects), its Q-Links, and a desktop layout.
//  Tests that once read another plugin's folder from this machine use it, so they run everywhere.
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
enum TestSkins {

    /// Builds the project in a new temporary folder; the caller removes it.
    static func makeProject() throws -> URL {
        let project = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-skin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)

        let touch = SkinDocument(folder: project, tui: SkinTemplates.blankTUI(tabName: "Main", background: "ff1e1d1e"),
                                 qlinks: nil, params: ParameterTable())
        var options = LibraryOptions()
        for (n, id) in ["knob-arc", "toggle-lamp", "overlay-knob", "overlay-menu"].enumerated() {
            options.parameter = n
            options.origin = CGPoint(x: 40 + 200 * CGFloat(n), y: 80)
            let made = try #require(ComponentLibrary.items.first { $0.id == id }?.make(.glowOnNight, options))
            try AssetWriter.write(made.assets, into: project)
            touch.addComponent(made)
        }
        // A skin with controls has Q-Links; the document starts them and writes them next to the skin.
        touch.edit({ _ in }, qlinks: { _ in })
        try touch.save()

        let desktop = try SkinDocument.createDesktopLayout(.desktop, at: project)
        let rect = CGRect(x: 40, y: 60, width: 80, height: 80)
        desktop.addComponent(GeneratedComponent(
            entries: [EntryBuilder.entry(name: "knob", type: "GuiKnob", data: .object(JSONObject(pairs: [("version", .int(1))])),
                                         rect: rect, parameter: 1)], bounds: rect))
        try desktop.save()
        return project
    }
}
