//
//  RecentProjectsTests.swift
//  MPC UI StudioTests
//

import Foundation
import Testing
@testable import MPC_UI_Studio

struct RecentProjectsTests {

    @Test func openingMovesAProjectToTheFrontAndKeepsFive() {
        var paths = ["/p/a", "/p/b", "/p/c", "/p/d", "/p/e"]
        paths = RecentProjects.adding("/p/c", to: paths)
        #expect(paths == ["/p/c", "/p/a", "/p/b", "/p/d", "/p/e"])
        paths = RecentProjects.adding("/p/f", to: paths)
        #expect(paths == ["/p/f", "/p/c", "/p/a", "/p/b", "/p/d"])
    }

    @Test func goneFoldersAreSkippedAndTheListIsToppedUpWithoutDuplicates() {
        let candidates = ["/p/x", "/p/a", "/p/y", "/p/z", "/p/w"].map { URL(fileURLWithPath: $0) }
        let list = RecentProjects.list(recent: ["/p/a", "/p/gone"], candidates: candidates) { $0 != "/p/gone" }
        #expect(list.map(\.path) == ["/p/a", "/p/x", "/p/y", "/p/z", "/p/w"])
    }

    @Test func temporaryFoldersAreNeverRemembered() {
        let temp = FileManager.default.temporaryDirectory.appending(path: "arp-123").path
        #expect(!RecentProjects.isRememberable(temp))
        #expect(!RecentProjects.isRememberable("/var/folders/zb/abc/T/arpfull-1"))
        #expect(RecentProjects.isRememberable("/Users/someone/Development/mpc-plugins/OM-12"))
        // Ones already stored are dropped from the list.
        let list = RecentProjects.list(recent: [temp, "/p/a"], candidates: []) { _ in true }
        #expect(list.map(\.path) == ["/p/a"])
    }
}
