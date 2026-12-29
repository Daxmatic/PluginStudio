import CoreGraphics
import Foundation
import Testing
@testable import MPC_UI_Studio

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
