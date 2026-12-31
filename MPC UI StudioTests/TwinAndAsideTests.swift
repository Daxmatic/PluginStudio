//
//  TwinAndAsideTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct TwinAndAsideTests {

    private func skin(names: [String], at slots: [(row: Int, column: Int)]) throws -> (SkinDocument, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-twins-\(UUID().uuidString)")
        let skin = SkinDocument.blank(in: folder)
        skin.params = ParameterTable(parameters: names.enumerated().map { PluginParameter(index: $0.offset, name: $0.element, kind: .float) })
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        for (n, slot) in slots.enumerated() {
            var options = LibraryOptions()
            options.parameter = n
            options.origin = CGPoint(x: QLinks.slotX[slot.column], y: QLinks.slotY[slot.row])
            let made = try #require(item.make(Theme.glowOnNight, options))
            try AssetWriter.write(made.assets, into: skin.folder)
            skin.addComponent(made)
        }
        return (skin, folder)
    }

    private func slot(of parameter: Int, in skin: SkinDocument, tab: SkinTab? = nil) -> SlotGrid.Area? {
        guard let tab = tab ?? skin.currentTab else { return nil }
        return skin.slotBlocks(on: tab).first { $0.parameter == parameter }?.area
    }

    @Test func twinsAreNamesThatDifferByOneLetterOrNumber() {
        #expect(PageOrganiser.twinKey("Osc A Pitch")?.base == PageOrganiser.twinKey("Osc B Pitch")?.base)
        #expect(PageOrganiser.twinKey("Env 1 Attack")?.mark == "1")
        #expect(PageOrganiser.twinKey("Filter Cutoff") == nil)
        #expect(PageOrganiser.twinGroups(["Osc A", "Filter", "Osc B"]) == [2: 0])
    }

    @Test func aTwinGroupGetsTheSameSlotsOnTheNextPage() {
        let one = PageOrganiser.Unit(laneSpan: 1, length: 1)
        // Osc A: Pitch, Wave, Level; Osc B: Wave, Pitch (other order), Level.
        let plan = PageOrganiser.plan(units: Array(repeating: one, count: 6), groups: [[0, 1, 2], [3, 4, 5]],
                                      twinOf: [1: 0], partner: [3: 1, 4: 0, 5: 2], mode: .nextPage)
        #expect(plan.placements[4] == .init(page: 1, lane: 0, position: 0))   // B Pitch where A Pitch is
        #expect(plan.placements[3] == .init(page: 1, lane: 0, position: 1))
        #expect(plan.placements[5] == .init(page: 1, lane: 0, position: 2))
    }

    @Test func alignedTwinsSitInTheNextLaneLinedUp() {
        let one = PageOrganiser.Unit(laneSpan: 1, length: 1)
        let plan = PageOrganiser.plan(units: Array(repeating: one, count: 4), groups: [[0, 1], [2, 3]],
                                      twinOf: [1: 0], partner: [2: 1, 3: 0], mode: .aligned)
        #expect(plan.placements[3] == .init(page: 0, lane: 1, position: 0))
        #expect(plan.placements[2] == .init(page: 0, lane: 1, position: 1))
    }

    @Test func movingToTwinSlotsMovesWhatIsThereAside() throws {
        // Page F1: Osc A Pitch top-left. Osc B Pitch also on F1, at the bottom right.
        let (skin, folder) = try skin(names: ["Osc A Pitch", "Osc B Pitch", "Glide"], at: [(0, 0), (3, 3), (2, 2)])
        defer { try? FileManager.default.removeItem(at: folder) }
        skin.addSubPage(toFunctionKey: 0, named: "Osc B")
        let second = try #require(skin.currentTab)
        // Glide, on the sub-page, sits in the top-left slot Osc B Pitch is about to take.
        skin.currentTabIndex = 0
        let firstPage = try #require(skin.currentTab)
        let glide = try #require(skin.slotBlocks(on: firstPage).first { $0.parameter == 2 })
        _ = skin.moveToPage(glide.nodes, to: second, placement: .slot(row: 0, column: 0))

        let first = try #require(skin.currentTab)
        let oscB = try #require(skin.slotBlocks(on: first).first { $0.parameter == 1 })
        let subPage = try #require(skin.tabs.first { $0.fnKeySubIndex == 1 })
        let outcome = skin.moveToPage(oscB.nodes, to: subPage, placement: .twinSlots)
        guard case .moved(let result) = outcome else { Issue.record("refused: \(outcome)"); return }
        #expect(result.movedAside == 1)
        let page = try #require(skin.tabs.first { $0.fnKeySubIndex == 1 })
        #expect(slot(of: 1, in: skin, tab: page) == SlotGrid.Area(columns: 0...0, rows: 0...0))
        #expect(slot(of: 2, in: skin, tab: page) == SlotGrid.Area(columns: 1...1, rows: 0...0))
    }

    @Test func droppingOnAnotherComponentSwapsThem() throws {
        let (skin, folder) = try skin(names: ["Cutoff", "Reso"], at: [(0, 0), (0, 1)])
        defer { try? FileManager.default.removeItem(at: folder) }
        let tab = try #require(skin.currentTab)
        let cutoff = try #require(skin.slotBlocks(on: tab).first { $0.parameter == 0 })
        let ids = Set(cutoff.nodes.map(\.id))
        // Drag Cutoff most of the way onto Reso's slot.
        let delta = CGSize(width: 300, height: 6)
        skin.beginGesture()
        skin.move(ids: ids, by: delta)
        let message = skin.settleDrop(of: ids, movedBy: delta)
        skin.endGesture()
        #expect(message != nil)
        #expect(slot(of: 0, in: skin) == SlotGrid.Area(columns: 1...1, rows: 0...0))
        #expect(slot(of: 1, in: skin) == SlotGrid.Area(columns: 0...0, rows: 0...0))
        // Snapped exactly: Cutoff now sits where Reso sat, to the pixel.
        let after = try #require(skin.currentTab)
        let moved = try #require(skin.slotBlocks(on: after).first { $0.parameter == 0 })
        #expect(moved.rect.minX - QLinks.slotX[1] == cutoff.rect.minX - QLinks.slotX[0])
        #expect(moved.rect.minY == cutoff.rect.minY)
        // One undo step brings both back.
        skin.undo()
        #expect(slot(of: 0, in: skin) == SlotGrid.Area(columns: 0...0, rows: 0...0))
    }

    @Test func componentsFromOtherPagesComeToTheFreeSlotsHereInOneStep() throws {
        // Page 1 has Cutoff (top-left) and Reso; a sub-page gets Glide; then a fresh sub-page to gather on.
        let (skin, folder) = try skin(names: ["Cutoff", "Reso", "Glide"], at: [(0, 0), (0, 1), (1, 0)])
        defer { try? FileManager.default.removeItem(at: folder) }
        skin.addSubPage(toFunctionKey: 0, named: "Two")
        let two = try #require(skin.currentTab)
        skin.currentTabIndex = 0
        let first = try #require(skin.currentTab)
        let glide = try #require(skin.slotBlocks(on: first).first { $0.parameter == 2 })
        _ = skin.moveToPage(glide.nodes, to: two, placement: .samePlace)
        skin.addSubPage(toFunctionKey: 0, named: "Fresh")
        let fresh = try #require(skin.currentTab)

        let pageOne = try #require(skin.tabs.first { $0.fnKeySubIndex == 0 })
        let pageTwo = try #require(skin.tabs.first { $0.fnKeySubIndex == 1 })
        let reso = try #require(skin.slotBlocks(on: pageOne).first { $0.parameter == 1 })
        let glideNow = try #require(skin.slotBlocks(on: pageTwo).first { $0.parameter == 2 })
        let undoBefore = skin.undoMark
        let result = skin.bringToCurrentPage([(pageOne.index, reso.nodes.map(\.id)), (pageTwo.index, glideNow.nodes.map(\.id))])
        #expect(result.moved == 2 && result.problems.isEmpty)
        #expect(skin.currentTab?.index == fresh.index)
        let here = try #require(skin.currentTab)
        #expect(Set(skin.slotBlocks(on: here).compactMap(\.parameter)) == [1, 2])
        #expect(skin.undoMark == undoBefore + 1)
    }

    @Test func matchingTwinsLaysThePageOutLikeItsTwinsPage() throws {
        // F1: Osc A Pitch and Osc A Wave on the top row. The sub-page gets Osc B Pitch, Osc B Wave and Glide, elsewhere.
        let (skin, folder) = try skin(names: ["Osc A Pitch", "Osc A Wave", "Osc B Pitch", "Osc B Wave", "Glide"],
                                      at: [(0, 0), (0, 1), (1, 1), (2, 0), (3, 3)])
        defer { try? FileManager.default.removeItem(at: folder) }
        skin.addSubPage(toFunctionKey: 0, named: "Osc B")
        let second = try #require(skin.currentTab)
        skin.currentTabIndex = 0
        let first = try #require(skin.currentTab)
        let moving = skin.slotBlocks(on: first).filter { [2, 3, 4].contains($0.parameter ?? -1) }.flatMap(\.nodes)
        _ = skin.moveToPage(moving, to: second, placement: .samePlace)
        // Glide is dragged to the slot Osc B Pitch is about to take.
        skin.currentTabIndex = second.index
        let page = try #require(skin.currentTab)
        let glideNow = try #require(skin.slotBlocks(on: page).first { $0.parameter == 4 })
        skin.beginGesture()
        skin.move(ids: Set(glideNow.nodes.map(\.id)), by: CGSize(width: QLinks.slotX[0] - QLinks.slotX[3], height: QLinks.slotY[0] - QLinks.slotY[3]))
        skin.endGesture()
        #expect(slot(of: 4, in: skin) == SlotGrid.Area(columns: 0...0, rows: 0...0))
        #expect(skin.twinCount == 2)

        let undoBefore = skin.undoMark
        let match = try #require(skin.matchTwins())
        #expect(match == SkinDocument.TwinMatch(matched: 2, movedAside: 1, stuck: 0))
        #expect(slot(of: 2, in: skin) == SlotGrid.Area(columns: 0...0, rows: 0...0))
        #expect(slot(of: 3, in: skin) == SlotGrid.Area(columns: 1...1, rows: 0...0))
        #expect(slot(of: 4, in: skin) == SlotGrid.Area(columns: 2...2, rows: 0...0))
        #expect(skin.undoMark == undoBefore + 1)
    }

    @Test func aBankOfButtonsGetsOneGroupOutline() throws {
        let item = try #require(ComponentLibrary.items.first { $0.id == "button-bank-2x2" })
        var options = LibraryOptions()
        options.origin = CGPoint(x: QLinks.slotX[0], y: QLinks.slotY[0])
        options.parameter = 0
        let made = try #require(item.make(Theme.glowOnNight, options))
        let frame = CGRect(x: 13, y: 35, width: 1260, height: 127)
        let list = GroupOutline.rewritten(made.entries, frames: [frame], settings: GroupOutline.Settings())
        #expect(list.filter(GroupOutline.isOutline).count == 1)
    }

    @Test func aLeadingLetterIsTheTwinMark() {
        #expect(PageOrganiser.twinKey("A On")?.base == PageOrganiser.twinKey("B On")?.base)
        // B Pitch 1 is the twin of A Pitch 1, not of B Pitch 2.
        #expect(PageOrganiser.twinKey("B Pitch 1")?.mark == "B")
        #expect(PageOrganiser.twinKey("B Pitch 1")?.base == PageOrganiser.twinKey("A Pitch 1")?.base)
        #expect(PageOrganiser.twinKey("B Pitch 1")?.base != PageOrganiser.twinKey("B Pitch 2")?.base)
    }

    @Test func twinSectionsInTwoAreasOfOnePageGetTheSameLayout() throws {
        // A in the left area, B in the right one, laid out differently, with B Algorithm stray in A's area.
        let names = ["A On", "A Mix", "B Algorithm", "A Pitch 1", "A Algorithm", "A Time", "A Feedback", "A Pitch 2",
                     "B On", "B Pitch 1", "B Time", "B Feedback", "B Pitch 2", "B Mix"]
        let slots = [(0, 0), (0, 1), (1, 0), (1, 1), (2, 0), (2, 1), (3, 0), (3, 1),
                     (0, 2), (0, 3), (1, 2), (1, 3), (2, 2), (2, 3)]
        let (skin, folder) = try skin(names: names, at: slots.map { (row: $0.0, column: $0.1) })
        defer { try? FileManager.default.removeItem(at: folder) }
        let tab = try #require(skin.currentTab)
        skin.setQLinkFrames([CGRect(x: 13, y: 35, width: 618, height: 579), CGRect(x: 653, y: 35, width: 618, height: 579)], for: tab)
        let match = try #require(skin.matchTwins())
        #expect(match.matched == 14 && match.stuck == 0)
        func at(_ name: String) -> SlotGrid.Area? { names.firstIndex(of: name).flatMap { slot(of: $0, in: skin) } }
        for name in names where name.hasPrefix("A ") {
            let a = try #require(at(name))
            let b = try #require(at("B" + name.dropFirst()))
            #expect(b.columns.lowerBound == a.columns.lowerBound + 2 && b.rows == a.rows, "\(name)")
        }
    }

    @Test func choosingAParameterForAQLinkMovesItsControlBesideTheKnob() throws {
        let (skin, folder) = try skin(names: ["Cutoff", "Reso"], at: [(0, 0), (2, 3)])
        defer { try? FileManager.default.removeItem(at: folder) }
        let tab = try #require(skin.currentTab)
        let before = skin.undoMark
        // Q-Link 13 is beside the top-left slot, where Cutoff is: Reso goes there and Cutoff to Reso's old slot.
        #expect(skin.assignQLink(13, to: 1, for: tab, moving: true))
        #expect(slot(of: 1, in: skin) == SlotGrid.Area(columns: 0...0, rows: 0...0))
        #expect(slot(of: 0, in: skin) == SlotGrid.Area(columns: 3...3, rows: 2...2))
        let now = try #require(skin.currentTab)
        let links = try #require(skin.qlinkAssignments(for: now))
        #expect(links[12] == 1)
        #expect(skin.undoMark == before + 1)
    }
}
