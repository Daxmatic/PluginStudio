//
//  SlotGridTests.swift
//  MPC UI StudioTests
//
//  Slot areas (one slot or a block), the checks for widgets sticking out of them or across Q-Link groups,
//  and Fix all bringing components back inside.
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct SlotGridTests {

    private func temp(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "mpcstudio-\(name)-\(UUID().uuidString)")
    }

    private let empty = JSON.object(JSONObject(pairs: []))

    @Test func areasAreTheBlockOfSlotsAComponentCovers() throws {
        let single = try #require(SlotGrid.area(for: CGRect(x: 343, y: 196, width: 278, height: 107)))
        #expect(single.columns == 1...1 && single.rows == 1...1 && single.isSingle)

        let wide = try #require(SlotGrid.area(for: CGRect(x: 23, y: 45, width: 598, height: 107)))
        #expect(wide.columns == 0...1 && wide.rows == 0...0)
        #expect(wide.rect == CGRect(x: 23, y: 45, width: 598, height: 107))

        let tall = try #require(SlotGrid.area(for: CGRect(x: 663, y: 346, width: 278, height: 258)))
        #expect(tall.columns == 2...2 && tall.rows == 2...3)

        // Hanging a little into the gap does not make it a two-slot component; it sticks out.
        let wider = try #require(SlotGrid.area(for: CGRect(x: 13, y: 45, width: 300, height: 107)))
        #expect(wider.isSingle)
        #expect(SlotGrid.overhang(of: CGRect(x: 13, y: 45, width: 300, height: 107), in: wider.rect) == 12)

        // A small widget belongs to the slot it sits in.
        #expect(SlotGrid.area(for: CGRect(x: 400, y: 220, width: 60, height: 30))?.isSingle == true)
        // Page backgrounds and the header are not on the grid.
        #expect(SlotGrid.area(for: CGRect(x: 0, y: 0, width: 1280, height: 628)) == nil)
    }

    @Test func spansMustStayInsideOneFocusGroup() throws {
        let rows = QLinks.groupBounds(rows: true).compactMap(RectString.parse)
        let columns = QLinks.groupBounds(rows: false).compactMap(RectString.parse)
        let wide = SlotGrid.Area(columns: 0...1, rows: 0...0)
        let tall = SlotGrid.Area(columns: 0...0, rows: 0...1)
        #expect(SlotGrid.fitsOneGroup(wide, groups: rows) && !SlotGrid.fitsOneGroup(wide, groups: columns))
        #expect(SlotGrid.fitsOneGroup(tall, groups: columns) && !SlotGrid.fitsOneGroup(tall, groups: rows))
        #expect(!SlotGrid.fitsOneGroup(SlotGrid.Area(columns: 0...1, rows: 0...1), groups: rows))
        #expect(SlotGrid.fitsOneGroup(tall, groups: []))
    }

    @Test func onlyPagesLaidOutOnTheGridAreChecked() throws {
        #expect(SlotGrid.usesGrid(groups: QLinks.groupBounds(rows: true).compactMap(RectString.parse)))
        #expect(SlotGrid.usesGrid(groups: QLinks.groupBounds(rows: false).compactMap(RectString.parse)))
        // A shorter group of two slots is still on the grid.
        #expect(SlotGrid.usesGrid(groups: [CGRect(x: 13, y: 336, width: 618, height: 127)]))
        // Layouts of their own: different columns, or groups that frame no block of slots.
        #expect(!SlotGrid.usesGrid(groups: [CGRect(x: 38, y: 0, width: 248, height: 624), CGRect(x: 358, y: 0, width: 248, height: 624)]))
        #expect(!SlotGrid.usesGrid(groups: [CGRect(x: 30, y: 194, width: 592, height: 110)]))
        #expect(!SlotGrid.usesGrid(groups: []))
    }

    @Test func theChecksReportWidgetsOutsideTheirSlotsOrGroups() throws {
        let doc = SkinDocument.blank(in: temp("slotlint"))
        let tab0 = try #require(doc.currentTab)
        doc.setQLinkDirection(.row, for: tab0)
        doc.addComponent(GeneratedComponent(entries: [
            EntryBuilder.entry(name: "Fits", type: "tape knobUni", data: empty, rect: CGRect(x: 23, y: 45, width: 278, height: 107), parameter: 1),
            EntryBuilder.entry(name: "Wide", type: "tape knobUni", data: empty, rect: CGRect(x: 343, y: 45, width: 598, height: 107), parameter: 2),
            EntryBuilder.entry(name: "Tall", type: "tape knobUni", data: empty, rect: CGRect(x: 23, y: 196, width: 278, height: 258), parameter: 3),
            EntryBuilder.entry(name: "Hangs out", type: "Label", data: empty, rect: CGRect(x: 983, y: 497, width: 278, height: 130), parameter: nil)
        ]))
        let issues = SkinLinter.lint(tab: try #require(doc.currentTab), folder: doc.folder)
        func about(_ name: String) -> [String] { issues.map(\.message).filter { $0.contains("“\(name)”") && ($0.contains("slot") || $0.contains("focus")) } }
        #expect(about("Fits").isEmpty)
        #expect(about("Wide").isEmpty)                                            // two side by side, inside its row
        #expect(about("Tall").contains { $0.contains("across two Q-Link focus groups") })
        #expect(about("Hangs out").contains { $0.contains("sticks out of its slot by 23 px") })
    }

    @Test func severalSelectedComponentsFitToTheirSlotsInOneUndoStep() throws {
        let doc = SkinDocument.blank(in: temp("fitmany"))
        doc.addComponent(GeneratedComponent(entries: [
            EntryBuilder.entry(name: "A", type: "tape knobUni", data: empty, rect: CGRect(x: 30, y: 60, width: 278, height: 107), parameter: 1),
            EntryBuilder.entry(name: "B", type: "tape knobUni", data: empty, rect: CGRect(x: 360, y: 200, width: 278, height: 107), parameter: 2)
        ]))
        let model = AppModel(components: ComponentStore(root: temp("fitmany-store")))
        model.setPreviewSkin(doc, folder: doc.folder)
        let tops = try #require(doc.currentTab?.nodes.filter { $0.depth == 0 })
        let mark = doc.undoMark
        model.fitToSlots(doc.componentTops(of: tops))
        #expect(doc.currentTab?.nodes.first { $0.name == "A" }?.rect == CGRect(x: 23, y: 45, width: 278, height: 107))
        #expect(doc.currentTab?.nodes.first { $0.name == "B" }?.rect == CGRect(x: 343, y: 196, width: 278, height: 107))
        #expect(doc.undoMark == mark + 1)
    }

    @Test func fixAllBringsComponentsInsideTheirSlotsAsOneUndoStep() throws {
        let doc = SkinDocument.blank(in: temp("slotfix"))
        let moved = CGRect(x: 353, y: 230, width: 278, height: 107)              // 10 px right, 34 px down of its slot
        doc.addComponent(GeneratedComponent(entries: [
            EntryBuilder.entry(name: "Off", type: "tape knobUni", data: empty, rect: moved, parameter: 1),
            EntryBuilder.entry(name: "Wide", type: "tape knobUni", data: empty, rect: CGRect(x: 23, y: 497, width: 598, height: 107), parameter: 2)
        ]))
        doc.setQLinkDirection(.row, for: try #require(doc.currentTab))
        let model = AppModel(components: ComponentStore(root: temp("slotfix-store")))
        model.setPreviewSkin(doc, folder: doc.folder)
        let undoBefore = doc.undoMark

        let report = model.fixAllIssues()
        #expect(report.slots == 1)
        let off = try #require(doc.currentTab?.nodes.first { $0.name == "Off" })
        #expect(off.rect == CGRect(x: 343, y: 196, width: 278, height: 107))
        #expect(doc.currentTab?.nodes.first { $0.name == "Wide" }?.rect == CGRect(x: 23, y: 497, width: 598, height: 107))
        #expect(doc.undoMark == undoBefore + 1)

        doc.undo()
        #expect(doc.currentTab?.nodes.first { $0.name == "Off" }?.rect == moved)
    }
}
