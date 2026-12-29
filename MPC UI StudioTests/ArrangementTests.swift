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

    @Test func distributingInAFrameLeavesEqualMarginsToo() {
        let rects = [CGRect(x: 30, y: 0, width: 100, height: 10), CGRect(x: 500, y: 0, width: 100, height: 10)]
        let frame = CGRect(x: 0, y: 0, width: 400, height: 50)
        let out = apply(rects, Arrangement.distribute(rects, horizontal: true, in: frame))
        #expect(abs(out[0].minX - (out[1].minX - out[0].maxX)) < 0.001)
        #expect(abs((frame.maxX - out[1].maxX) - out[0].minX) < 0.001)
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
