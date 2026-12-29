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
        // Narrower frames running down whole columns, centred on the slots, as some templates draw them.
        #expect(SlotGrid.usesGrid(groups: [CGRect(x: 38, y: 0, width: 248, height: 624), CGRect(x: 358, y: 0, width: 248, height: 624)]))
        // Layouts of their own: groups that frame no block of slots and run along no whole column or row.
        #expect(!SlotGrid.usesGrid(groups: [CGRect(x: 19, y: 19, width: 94, height: 426), CGRect(x: 14, y: 450, width: 630, height: 174)]))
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

    @Test func aSharedComponentFitsTheNarrowFocusFrameWithAllItsUses() throws {
        // A template page whose focus frames are columns 248 px wide, centred on the 278 px slots, and a shared
        // component (focus, name, knob, card picture) placed in two slots at the full slot size.
        let doc = SkinDocument.blank(in: temp("sharedfit"))
        let card = try #require(AssetRenderer.render(width: 278, height: 107) { ctx in
            ctx.setFillColor(RGBA(0x202020).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 278, height: 107))
        })
        try AssetWriter.write(["studio/card.png": try #require(AssetRenderer.png(card))], into: doc.folder)
        let parts: [JSON] = [
            EntryBuilder.entry(name: "card", type: "Image", data: .object(JSONObject(pairs: [("image", .string("studio/card.png"))])),
                               rect: CGRect(x: 0, y: 0, width: 278, height: 107), parameter: nil),
            EntryBuilder.entry(name: "focus", type: "Focus", data: empty, rect: CGRect(x: 0, y: 0, width: 278, height: 107), parameter: nil),
            EntryBuilder.entry(name: "name", type: "Label", data: empty, rect: CGRect(x: 15, y: 6, width: 135, height: 34), parameter: nil),
            EntryBuilder.entry(name: "knob", type: "Knob", data: empty, rect: CGRect(x: 180, y: 14, width: 80, height: 80), parameter: nil)
        ]
        let definition = JSON.object(JSONObject(pairs: [("version", .int(2)), ("componentsData", .array(parts))]))
        let tab = try #require(doc.currentTab)
        doc.edit { tree in
            tree.setValue(.array([.object(JSONObject(pairs: [("key", .string("faderBlock")), ("value", definition)]))]),
                          at: [.key("pageData"), .key("componentDefinitions"), .key("localComponentDefinitions")])
            tree.setValue(.array(QLinks.slotX.map { JSON.string("\(Int($0) + 15) 0 248 624") }), at: tab.tabPath + [.key("qlinkBoundsData")])
        }
        for (x, parameter) in [(663.0, 1), (343.0, 2)] {
            doc.addComponent(GeneratedComponent(entries: [
                EntryBuilder.entry(name: "Use \(parameter)", type: "faderBlock", data: empty,
                                   rect: CGRect(x: x, y: 196, width: 278, height: 107), parameter: parameter)
            ]))
        }
        let model = AppModel(components: ComponentStore(root: temp("sharedfit-store")))
        model.setPreviewSkin(doc, folder: doc.folder)
        #expect(SlotGrid.usesGrid(groups: try #require(doc.currentTab).qlinkBounds))
        let before = SkinLinter.lint(tab: try #require(doc.currentTab), folder: doc.folder).filter { $0.message.contains("sticks out") }
        #expect(before.count == 2)

        let use = try #require(doc.currentTab?.nodes.first { $0.name == "Use 1" })
        let mark = doc.undoMark
        model.fitGroupToSlot(containing: use)
        let nodes = try #require(doc.currentTab?.nodes)
        #expect(nodes.first { $0.name == "Use 1" }?.rect == CGRect(x: 678, y: 196, width: 248, height: 107))
        #expect(nodes.first { $0.name == "Use 2" }?.rect == CGRect(x: 358, y: 196, width: 248, height: 107))
        let focus = nodes.filter { $0.depth > 0 && $0.type == "Focus" }
        #expect(focus.count == 2 && focus.allSatisfy { $0.rect.width == 248 })
        #expect(nodes.filter { $0.depth > 0 && $0.type == "Knob" }.allSatisfy { $0.rect.width == 80 })   // knobs keep their size
        let picture = try #require(nodes.first { $0.depth > 0 && $0.type == "Image" }?.data["image"]?.stringValue)
        #expect(picture != "studio/card.png")
        #expect(TouchFit.pixelSize(at: doc.folder.appending(path: picture)) == CGSize(width: 248, height: 107))
        #expect(SkinLinter.lint(tab: try #require(doc.currentTab), folder: doc.folder).allSatisfy { !$0.message.contains("sticks out") })
        #expect(doc.undoMark == mark + 1)

        doc.undo()
        #expect(doc.currentTab?.nodes.first { $0.name == "Use 1" }?.rect == CGRect(x: 663, y: 196, width: 278, height: 107))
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
