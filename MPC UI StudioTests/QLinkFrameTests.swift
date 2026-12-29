import Foundation
import CoreGraphics
import Testing
@testable import MPC_UI_Studio

@MainActor
struct QLinkFrameTests {

    @Test func theBankOptionsListRowsTopFirstThenRowsBottomFirstThenColumns() {
        #expect(BankDirection.allCases == [.rowTopDown, .row, .column, .columnBottomUp])
    }

    @Test func editedFramesAreWrittenToThePageAndUndoneTogether() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let tab = try #require(skin.currentTab)
        let frames = QLinks.groupBounds(rows: false).compactMap(RectString.parse)
        var changed = frames
        changed[0].size.height -= 100
        skin.setQLinkFrames(changed, for: tab)
        #expect(try #require(skin.currentTab).qlinkBounds == changed)
        skin.undo()
        #expect(try #require(skin.currentTab).qlinkBounds == tab.qlinkBounds)
    }
}
