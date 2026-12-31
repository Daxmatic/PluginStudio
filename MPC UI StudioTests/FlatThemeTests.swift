//
//  FlatThemeTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

struct FlatThemeTests {

    private func item(_ id: String) throws -> LibraryItem {
        try #require(ComponentLibrary.items.first { $0.id == id })
    }

    private func bounds(_ entry: JSON) -> CGRect? {
        entry["bounds"]?["bounds"]?.stringValue.flatMap(RectString.parse)
    }

    @Test func flatThemesAreReadableAndFindable() {
        for theme in Theme.flat {
            #expect(theme.isFlat)
            #expect(theme.textContrast >= ContrastGrade.required, "\(theme.name) text")
            #expect(theme.mutedTextContrast >= ContrastGrade.required, "\(theme.name) muted text")
            #expect(RGBA.contrast(ComponentLibrary.titleColour(theme), theme.page) >= ContrastGrade.required, "\(theme.name) titles")
            #expect(Theme.builtIn.contains { $0.id == theme.id })
        }
        #expect(Set(Theme.builtIn.map(\.id)).count == Theme.builtIn.count)
    }

    @Test func everyLibraryItemDrawsInEveryFlatTheme() {
        for theme in Theme.flat {
            for item in ComponentLibrary.items { #expect(item.make(theme, LibraryOptions()) != nil, "\(item.id) in \(theme.name)") }
        }
    }

    @Test func theHeaderBarFillsTheStripAboveTheSlotsWithItsTitle() throws {
        var options = LibraryOptions()
        options.title = "Null-H90"
        options.subtitle = "Dual engine"
        let made = try #require(try item("header-bar").make(Theme.flat[0], options))
        #expect(made.bounds == CGRect(x: 0, y: 0, width: 1280, height: ComponentLibrary.headerHeight))
        #expect(made.bounds.maxY < QLinks.slotY[0])
        let texts = made.entries.filter { $0["componentData"]?["type"]?.stringValue == "Label" }
        #expect(texts.compactMap { $0["componentData"]?["data"]?["text"]?.stringValue } == ["Null-H90", "Dual engine"])
        // A fixed-text Label draws nothing while its handle is invalid: it is bound to parameter 0.
        for text in texts {
            #expect(text["componentData"]?["data"]?["type"]?.stringValue == "Text")
            #expect(text["handle remapping"]?["map"]?.arrayValue?.first?["value"]?.stringValue == "Parameter 0")
            #expect(text["bounds"]?["showWhenDataModelInvalid"]?.stringValue == "Show")
        }
    }

    @Test func theTabBarLightsTheChosenTabAndIsCentredInTheStrip() throws {
        var options = LibraryOptions()
        options.tabs = ["Engine A", "Engine B"]
        options.litTab = 1
        let theme = Theme.flat[0]
        let made = try #require(try item("tab-bar").make(theme, options))
        #expect(made.bounds.midX == 640)
        #expect(made.bounds.maxY <= QLinks.slotY[0])
        let texts = made.entries.filter { $0["componentData"]?["type"]?.stringValue == "Label" }
        #expect(texts.count == 2)
        let colours = texts.compactMap { $0["componentData"]?["data"]?["textStyle"]?["colour"]?.stringValue }
        #expect(colours == [theme.textMuted.argbString, theme.text.argbString])
        #expect(made.assets.keys.contains { $0.hasSuffix("-2-1.png") })
    }

    @Test func aSectionPanelSnapsBehindTheNearestFourSlotsWithItsTitleAbove() throws {
        var options = LibraryOptions()
        options.title = "Time / Pitch"
        options.origin = CGPoint(x: 900, y: 450)
        let made = try #require(try item("section-panel").make(Theme.flat[0], options))
        let panel = made.bounds
        let slots = CGRect(x: QLinks.slotX[2], y: QLinks.slotY[2], width: QLinks.slotX[3] + SlotGrid.slotSize.width - QLinks.slotX[2],
                           height: QLinks.slotY[3] + SlotGrid.slotSize.height - QLinks.slotY[2])
        #expect(panel.contains(slots))
        #expect(panel.insetBy(dx: 6, dy: 6) == slots)
        let title = try #require(made.entries.first { $0["componentData"]?["type"]?.stringValue == "Label" })
        let titleRect = try #require(bounds(title))
        // In the gap between the slot rows: above this panel, below the slots of the row above.
        #expect(titleRect.maxY <= panel.minY)
        #expect(titleRect.minY >= QLinks.slotY[1] + SlotGrid.slotSize.height)
    }

    @Test func aSectionPanelWithoutATitleIsOnlyThePanel() throws {
        let made = try #require(try item("section-panel").make(Theme.flat[0], LibraryOptions()))
        #expect(made.entries.count == 1)
        #expect(made.bounds.origin == CGPoint(x: QLinks.slotX[0] - 6, y: QLinks.slotY[0] - 6))
        #expect(made.bounds.minY >= ComponentLibrary.headerHeight)
    }
}
