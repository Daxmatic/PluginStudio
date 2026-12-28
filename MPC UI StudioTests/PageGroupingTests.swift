import Foundation
import Testing
@testable import MPC_UI_Studio

struct PageGroupingTests {

    private func skin() -> SkinDocument {
        let doc = SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-pages-\(UUID().uuidString)"), tabName: "Main")
        doc.addTab(named: "Edit")
        doc.addTab(named: "Seq")
        return doc
    }

    @Test func aPageCanBecomeASubPageAndKeepsItsQLinks() throws {
        let doc = skin()
        let edit = try #require(doc.tabs.first { $0.name == "Edit" })
        doc.setQLink(3, to: 42, for: edit)                       // a marker assignment on "Edit"

        doc.move(edit, underFunctionKey: 0)                     // Edit becomes F1.2

        let moved = try #require(doc.tabs.first { $0.name == "Edit" })
        #expect(doc.keyLabel(of: moved) == "F1.2")
        #expect(doc.qlinkAssignments(for: moved)?[2] == 42)     // Q-Links followed the page
        let seq = try #require(doc.tabs.first { $0.name == "Seq" })
        #expect(doc.keyLabel(of: seq) == "F2")                  // the gap closed
        #expect(doc.currentTab?.name == moved.name || doc.currentTabIndex >= 0)
    }

    @Test func aSubPageCanBeLiftBackOut() throws {
        let doc = skin()
        let edit = try #require(doc.tabs.first { $0.name == "Edit" })
        doc.move(edit, underFunctionKey: 0)
        let sub = try #require(doc.tabs.first { $0.name == "Edit" })
        #expect(doc.canMakeMainPage(sub))
        doc.makeMainPage(sub)
        let lifted = try #require(doc.tabs.first { $0.name == "Edit" })
        #expect(lifted.fnKeySubIndex == 0)
        #expect(doc.pageGroups.count == 3)
    }

    @Test func subPagesAreAddedAfterTheExistingOnesAndCanBeReordered() throws {
        let doc = skin()
        doc.addSubPage(toFunctionKey: 0, named: "A")
        doc.addSubPage(toFunctionKey: 0, named: "B")
        #expect(doc.pageGroups.first?.pages.map(\.name) == ["Main", "A", "B"])
        let b = try #require(doc.tabs.first { $0.name == "B" })
        doc.movePage(b, by: -1)
        #expect(doc.pageGroups.first?.pages.map(\.name) == ["Main", "B", "A"])
        doc.undo()
        #expect(doc.pageGroups.first?.pages.map(\.name) == ["Main", "A", "B"])
    }
}
