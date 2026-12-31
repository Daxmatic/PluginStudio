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

    @Test func deletingAPageClosesTheGapAndTakesItsQLinksAlong() throws {
        let doc = skin()                                         // F1 Main, F2 Edit, F3 Seq
        let edit = try #require(doc.tabs.first { $0.name == "Edit" })
        let seq = try #require(doc.tabs.first { $0.name == "Seq" })
        doc.setQLink(3, to: 42, for: edit)
        doc.setQLink(5, to: 7, for: seq)
        let before = doc.undoMark

        doc.deletePage(edit)

        #expect(doc.tabs.map(\.name) == ["Main", "Seq"])
        let moved = try #require(doc.tabs.first { $0.name == "Seq" })
        #expect(doc.keyLabel(of: moved) == "F2")                // moved up into the free key
        #expect(doc.qlinkAssignments(for: moved)?[4] == 7)      // with its own Q-Links, not Edit's
        #expect(doc.undoMark == before + 1)
        doc.undo()
        #expect(doc.tabs.map(\.name) == ["Main", "Edit", "Seq"])
    }

    @Test func deletingAMainPageMakesItsFirstSubPageTheMainPage() throws {
        let doc = skin()
        doc.addSubPage(toFunctionKey: 0, named: "A")
        doc.addSubPage(toFunctionKey: 0, named: "B")
        let main = try #require(doc.tabs.first { $0.name == "Main" })
        doc.deletePage(main)
        #expect(doc.pageGroups.first?.pages.map(\.name) == ["A", "B"])
        let a = try #require(doc.tabs.first { $0.name == "A" })
        #expect(doc.keyLabel(of: a) == "F1")
    }

    @Test func theLastPageCannotBeDeleted() throws {
        let doc = SkinDocument.blank(in: FileManager.default.temporaryDirectory.appending(path: "mpcstudio-one-\(UUID().uuidString)"), tabName: "Only")
        let only = try #require(doc.currentTab)
        #expect(!doc.canDeletePage(only))
        doc.deletePage(only)
        #expect(doc.tabs.count == 1)
    }
}
