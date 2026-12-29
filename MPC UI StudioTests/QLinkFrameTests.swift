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

    @Test func framesAreKeptOnThePageAndNeverTiny() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let tab = try #require(skin.currentTab)
        skin.setQLinkFrames([CGRect(x: -50, y: 9000, width: 2, height: 99999)], for: tab)
        let frame = try #require(skin.currentTab?.qlinkBounds.first)
        #expect(frame.minX == 0 && frame.width == 12)
        #expect(frame.maxY <= tab.canvas.height && frame.height == tab.canvas.height)
    }

    @Test func aNewAreaFramesTheNextRowOrColumn() {
        let row = QLinks.newArea(index: 1, rows: true)
        #expect(row.minY == QLinks.slotY[1] - 10 && row.width == QLinks.slotX[3] + 278 - QLinks.slotX[0] + 20)
        let column = QLinks.newArea(index: 2, rows: false)
        #expect(column.minX == QLinks.slotX[2] - 10 && column.height == QLinks.slotY[3] + 107 - QLinks.slotY[0] + 20)
    }
}
