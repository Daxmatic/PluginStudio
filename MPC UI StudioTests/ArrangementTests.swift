import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct ArrangementTests {

    private func apply(_ rects: [CGRect], _ moves: [CGSize]) -> [CGRect] {
        zip(rects, moves).map { $0.offsetBy(dx: $1.width, dy: $1.height) }
    }

    @Test func distributingGivesEqualGapsNotEqualCentres() {
        // Different widths: equal centres would give unequal gaps.
        let rects = [CGRect(x: 0, y: 0, width: 100, height: 50), CGRect(x: 120, y: 0, width: 20, height: 50),
                     CGRect(x: 400, y: 0, width: 200, height: 50)]
        let out = apply(rects, Arrangement.distribute(rects, horizontal: true))
        let gaps = [out[1].minX - out[0].maxX, out[2].minX - out[1].maxX]
        #expect(abs(gaps[0] - gaps[1]) < 0.001)
        #expect(out[0].minX == 0 && out[2].maxX == 600)
    }

    @Test func aligningMovesOnlyAlongTheOtherAxis() {
        let rects = [CGRect(x: 10, y: 5, width: 20, height: 20), CGRect(x: 50, y: 40, width: 30, height: 10)]
        let out = apply(rects, Arrangement.align(rects, to: .left))
        #expect(out.map(\.minX) == [10, 10])
        #expect(out.map(\.minY) == rects.map(\.minY))
    }

    @Test func aComponentsPartsMoveTogether() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let nodes = try #require(skin.currentTab).nodes.filter { $0.depth == 0 && skin.canMove($0) }
        let units = skin.units(of: nodes)
        try #require(units.count >= 2)
        let before = units.map { $0.members.map(\.rect) }
        skin.align(nodes, to: .left)
        let after = skin.units(of: nodes)
        for (b, a) in zip(before, after) {
            // Every part of a unit shifted by the same amount.
            let shifts = zip(b, a.members.map(\.rect)).map { $1.minX - $0.minX }
            #expect(shifts.allSatisfy { abs($0 - shifts[0]) < 0.01 })
        }
    }
}

@MainActor
struct MatchSizeTests {
    @Test func matchingMakesSharedComponentsTheSameSizeInOneUndoStep() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let model = AppModel()
        model.setPreviewSkin(skin, folder: skin.folder)
        let cards = try #require(skin.currentTab).nodes.filter { $0.depth == 0 && $0.isContainer && !$0.isImported && skin.canMove($0) }
        try #require(cards.count >= 2)
        let before = cards.map(\.rect)
        let result = model.matchSizes(of: cards)
        let after = cards.compactMap { skin.node(id: $0.id)?.rect.size }
        if result.skipped == 0 { #expect(Set(after.map { "\(Int($0.width.rounded()))x\(Int($0.height.rounded()))" }).count == 1) }
        if result.matched > 0 {
            skin.undo()
            #expect(cards.compactMap { skin.node(id: $0.id)?.rect } == before)
        }
    }

    @Test func theSizeMostComponentsHaveWins() {
        let sizes = [CGSize(width: 232, height: 104), CGSize(width: 272, height: 104), CGSize(width: 272, height: 104)]
        #expect(AppModel.commonSize(of: sizes) == CGSize(width: 272, height: 104))
    }

    @Test func aTieKeepsTheFirstSize() {
        let sizes = [CGSize(width: 230, height: 100), CGSize(width: 270, height: 100)]
        #expect(AppModel.commonSize(of: sizes) == CGSize(width: 230, height: 100))
    }
}
