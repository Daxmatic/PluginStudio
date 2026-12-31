//
//  PageOrganiserTests.swift
//  MPC UI StudioTests
//

import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

@MainActor
struct PageOrganiserTests {

    @Test func groupsComeFromTheSharedFirstWords() {
        #expect(PageOrganiser.groupKey(for: "Osc 1 Pitch") == "Osc 1")
        #expect(PageOrganiser.groupKey(for: "Filter Cutoff") == "Filter")
        #expect(PageOrganiser.groupKey(for: "Volume") == nil)
        let groups = PageOrganiser.suggestedGroups(for: ["Osc 1 Pitch", "Osc 1 Wave", "Osc 2 Pitch", "Osc 2 Wave",
                                                         "Filter Cutoff", "filter Reso", "Volume", "Glide Time"])
        #expect(groups == ["Osc 1", "Osc 1", "Osc 2", "Osc 2", "Filter", "Filter", "Other", "Other"])
    }

    @Test func eachGroupStartsOnAFreshLaneAndOverflowsToTheNextPage() {
        let one = PageOrganiser.Unit(laneSpan: 1, length: 1)
        // Groups of 3, 5, 4, 4: lanes 0 | 1-2 | 3 | then the last one on page 1.
        let sizes = [3, 5, 4, 4]
        var start = 0
        let groups = sizes.map { n -> [Int] in defer { start += n }; return Array(start..<(start + n)) }
        let plan = PageOrganiser.plan(units: Array(repeating: one, count: 16), groups: groups)
        #expect(plan.bands == [
            .init(page: 0, group: 0, lanes: 0...0), .init(page: 0, group: 1, lanes: 1...2),
            .init(page: 0, group: 2, lanes: 3...3), .init(page: 1, group: 3, lanes: 0...0)
        ])
        #expect(plan.placements[3] == .init(page: 0, lane: 1, position: 0))
        #expect(plan.placements[7] == .init(page: 0, lane: 2, position: 0))
        #expect(plan.pageCount == 2)
    }

    @Test func aGroupThatDoesNotFitTheRestOfAPageMovesWhole() {
        let one = PageOrganiser.Unit(laneSpan: 1, length: 1)
        // 12 then 8: the 8 need two lanes and only one is left, so they start page 1.
        let plan = PageOrganiser.plan(units: Array(repeating: one, count: 20), groups: [Array(0..<12), Array(12..<20)])
        #expect(plan.bands.last == .init(page: 1, group: 1, lanes: 0...1))
    }

    @Test func organisingMovesComponentsQLinksAndMakesSubPages() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-organise-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let skin = SkinDocument.blank(in: folder)
        let names = ["Osc 1 Pitch", "Filter Cutoff", "Osc 1 Wave", "Filter Reso", "Env Attack", "Env Decay",
                     "LFO Rate", "LFO Depth", "Amp Level", "Amp Pan"]
        skin.params = ParameterTable(parameters: names.enumerated().map { PluginParameter(index: $0.offset, name: $0.element, kind: .float) })
        let item = try #require(ComponentLibrary.items.first { $0.id == "knob-arc" })
        // Ten knobs scattered over the grid, mixed up.
        for (n, _) in names.enumerated() {
            var options = LibraryOptions()
            options.parameter = n
            options.origin = CGPoint(x: QLinks.slotX[n % 4], y: QLinks.slotY[n / 4])
            let made = try #require(item.make(Theme.glowOnNight, options))
            try AssetWriter.write(made.assets, into: skin.folder)
            skin.addComponent(made)
        }
        let items = skin.organiseItems()
        #expect(items.count == 10)
        #expect(Set(items.map(\.group)) == ["Osc 1", "Filter", "Env", "LFO", "Amp"])

        let tabsBefore = skin.tabs.count
        let outcome = skin.organise(items, groupOrder: ["Osc 1", "Filter", "Env", "LFO", "Amp"], rows: true)
        #expect(outcome == .organised(groups: 5, pages: 2, newPages: 1))
        #expect(skin.tabs.count == tabsBefore + 1)

        // Row 0 holds Osc 1, row 1 Filter…; the knob beside each control edits it.
        let page = try #require(skin.currentTab)
        #expect(page.qlinkBounds.count == 4)
        let links = try #require(skin.qlinkAssignments(for: page))
        #expect(links[13 - 1] == 0 && links[14 - 1] == 2)     // top row: Osc 1 Pitch, Osc 1 Wave
        #expect(links[9 - 1] == 1 && links[10 - 1] == 3)      // second row: Filter
        let second = try #require(skin.tabs.first { $0.fnKeyIndex == page.fnKeyIndex && $0.fnKeySubIndex == page.fnKeySubIndex + 1 })
        let secondLinks = try #require(skin.qlinkAssignments(for: second))
        #expect(secondLinks[13 - 1] == 8 && secondLinks[14 - 1] == 9)  // Amp on the sub-page's top row

        skin.undo()
        #expect(skin.tabs.count == tabsBefore)
    }
}

struct LayoutPresetTests {

    @Test func everyPresetStaysOnTheGridAndCoversEachSlotOnce() {
        for preset in LayoutPreset.allCases {
            #expect(preset.areas.count <= QLinks.maxAreas)
            let cells = preset.areas.flatMap { a in a.rows.flatMap { r in a.columns.map { r * 4 + $0 } } }
            #expect(cells.sorted() == Array(0..<16), "\(preset)")
            #expect(SlotGrid.usesGrid(groups: preset.frames), "\(preset)")
        }
    }
}

extension LayoutPresetTests {
    @Test func theStandardRowsAndColumnsAreRecognised() {
        let rows = QLinks.groupBounds(rows: true).compactMap(RectString.parse)
        let columns = QLinks.groupBounds(rows: false).compactMap(RectString.parse)
        #expect(LayoutPreset.matching(rows) == .fourRows)
        #expect(LayoutPreset.matching(columns) == .fourColumns)
    }
}
