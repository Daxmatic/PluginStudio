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

    @Test func rebuiltRectanglesAreAllTheSameLengthAndKeepAChangedLength() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let tab = try #require(skin.currentTab)
        let standard = QLinks.areasMatchingLayout(tab, rows: true)
        #expect(Set(standard.map(\.width)).count == 1 && Set(standard.map(\.minX)).count == 1)
        #expect(standard.allSatisfy { $0.width == QLinks.slotX[3] + 278 - QLinks.slotX[0] + 20 })
        // One frame was shortened and another lengthened: all follow the longest.
        let edited = [CGRect(x: 13, y: 35, width: 600, height: 127), CGRect(x: 13, y: 185, width: 900, height: 127)]
        let kept = QLinks.areasMatchingLayout(tab, rows: true, keeping: edited)
        #expect(kept.allSatisfy { $0.width == 900 && $0.minX == 13 })
    }

    @Test func rebuildingEveryPageIsOneUndoStepAndLeavesThePageOnScreen() throws {
        let skin = try SkinDocument.open(try TestSkins.makeProject())
        let model = AppModel()
        model.setPreviewSkin(skin, folder: skin.folder)
        let page = skin.currentTabIndex
        let before = skin.tabs.map(\.qlinkBounds)
        let rebuilt = model.rebuildQLinkAreasOnAllPages()
        #expect(skin.currentTabIndex == page)
        // Each rebuilt page has equal frames.
        for tab in skin.tabs where !tab.qlinkBounds.isEmpty {
            #expect(Set(tab.qlinkBounds.map(\.size.width)).count == 1)
        }
        if rebuilt > 0 {
            skin.undo()
            #expect(skin.tabs.map(\.qlinkBounds) == before)
        }
    }

    @Test func stretchingTheOutlineScalesEachFrameInsideIt() {
        let old = CGRect(x: 0, y: 0, width: 400, height: 200)
        let a = CGRect(x: 0, y: 0, width: 400, height: 50), b = CGRect(x: 0, y: 100, width: 400, height: 100)
        let new = CGRect(x: 0, y: 0, width: 200, height: 400)   // half as wide, twice as tall
        #expect(QLinks.stretched(a, from: old, to: new) == CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect(QLinks.stretched(b, from: old, to: new) == CGRect(x: 0, y: 200, width: 200, height: 200))
    }
}
