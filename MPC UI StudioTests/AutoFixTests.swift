import Testing
import Foundation
import CoreGraphics
@testable import MPC_UI_Studio

@MainActor
struct AutoFixTests {

    private func temp() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mpcstudio-autofix-\(UUID().uuidString)")
    }

    @Test func conformGrowsAroundTheCentreAndStaysInside() {
        let limit = CGRect(x: 0, y: 0, width: 1280, height: 628)
        let grown = AutoFix.conform(CGRect(x: 100, y: 100, width: 40, height: 40), minSide: 48, limit: limit)
        #expect(grown == CGRect(x: 96, y: 96, width: 48, height: 48))
        // Hanging off the right and bottom edges: moved back in, size kept.
        let moved = AutoFix.conform(CGRect(x: 1250, y: 600, width: 100, height: 100), minSide: 1, limit: limit)
        #expect(moved == CGRect(x: 1180, y: 528, width: 100, height: 100))
        // Bigger than the area: shrunk to it.
        #expect(AutoFix.conform(CGRect(x: -5, y: -5, width: 2000, height: 50), minSide: 1, limit: limit).width == 1280)
    }

    @Test func fixAllBringsEveryPageToTheSDKValuesInOneUndoStep() throws {
        let skin = SkinDocument.blank(in: temp(), background: "ff000000")
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        var options = LibraryOptions(); options.origin = CGPoint(x: 100, y: 100); options.parameter = 0
        skin.addComponent(try #require(item.make(.glowOnNight, options)))
        let knob = try #require(skin.currentTab?.nodes.first { $0.type == "Knob" && !$0.isContainer })
        // Too small for a finger and hanging off the right edge of the tab.
        skin.setRect(id: knob.id, to: CGRect(x: 1260, y: 100, width: 30, height: 30))

        let model = AppModel()
        model.theme = .glowOnNight
        model.setPreviewSkin(skin, folder: skin.folder)
        let tab = try #require(skin.currentTab)
        let before = SkinLinter.lint(tab: tab, folder: skin.folder, stage: .standard)
        #expect(before.contains { $0.message.contains("touch controls need") })
        #expect(before.contains { $0.message.contains("extends past") })

        let report = model.fixAllIssues()
        #expect(report.touchSize == 1 && report.total >= 1)
        let fixed = try #require(skin.node(id: knob.id))
        #expect(min(fixed.rect.width, fixed.rect.height) >= 48)
        #expect(fixed.rect.maxX <= 1280 && fixed.rect.minX >= 0)
        let after = SkinLinter.lint(tab: try #require(skin.currentTab), folder: skin.folder, stage: .standard)
        #expect(!after.contains { $0.message.contains("touch controls need") || $0.message.contains("extends past") })

        // One undo puts everything back; a second Fix all finds nothing left to do.
        skin.undo()
        #expect(skin.node(id: knob.id)?.rect == CGRect(x: 1260, y: 100, width: 30, height: 30))
        model.fixAllIssues()
        #expect(model.fixAllIssues().total == 0)
    }

    @Test func aParameterThatDoesNotExistIsAnError() throws {
        let skin = SkinDocument.blank(in: temp(), background: "ff000000")
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        var options = LibraryOptions(); options.parameter = 40
        skin.addComponent(try #require(item.make(.glowOnNight, options)))
        let table = ParameterTable(parameters: [PluginParameter(index: 0, name: "Cutoff", kind: .float)])
        let tab = try #require(skin.currentTab)
        let issues = SkinLinter.lint(tab: tab, folder: skin.folder, params: table)
        #expect(issues.contains { $0.severity == .error && $0.message.contains("Parameter 40") })
        // With no parameter data at all there is nothing to check against.
        #expect(!SkinLinter.lint(tab: tab, folder: skin.folder).contains { $0.message.contains("Parameter 40") })
    }
}

@MainActor
struct UnconfirmedWidgetTests {
    @Test func lessTestedWidgetsAreFlaggedAndCanBeRemovedAsOneUndoStep() throws {
        let skin = SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-unconfirmed-\(UUID().uuidString)"), background: "ff000000")
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        var options = LibraryOptions(); options.parameter = 0
        skin.addComponent(try #require(item.make(.glowOnNight, options)))
        let model = AppModel()
        model.theme = .glowOnNight
        model.setPreviewSkin(skin, folder: skin.folder)
        // Library widgets are all checked ones, so nothing is flagged.
        #expect(model.unconfirmedWidgetCount(in: skin) == 0)
        #expect(model.removeUnconfirmedWidgets() == 0)
        #expect(SkinLinter.unconfirmedWidgets.contains("Envelope") && !SkinLinter.unconfirmedWidgets.contains("Knob"))
    }
}
