//
//  AppModel+QLinkAreas.swift
//  MPC UI Studio
//
//  Rebuilding the Q-Link focus areas of every page at once.
//

import Foundation

extension AppModel {

    /// Rebuild the focus areas of every page that has bound controls (equal frames, as on the current page), and fit
    /// each page's components to them. One undo step; the page on screen stays where it was.
    @discardableResult
    func rebuildQLinkAreasOnAllPages() -> Int {
        guard let skin, skin.isEditable, !skin.file.isDesktop else { return 0 }
        let original = skin.currentTabIndex
        let mark = skin.undoMark
        var pages = 0
        for index in skin.tabs.indices {
            skin.currentTabIndex = index
            guard let tab = skin.currentTab, tab.nodes.contains(where: { $0.depth == 0 && $0.handle != nil }) else { continue }
            let rows = (skin.qlinkDirection(for: tab) ?? .column).isRows
            skin.setQLinkFrames(QLinks.areasMatchingLayout(tab, rows: rows, keeping: tab.qlinkBounds), for: tab)
            fitPageToSlots()
            pages += 1
        }
        skin.currentTabIndex = original
        skin.collapseUndo(since: mark)
        statusMessage = pages == 0 ? "No page has controls to frame" : "Rebuilt the Q-Link areas on \(pages) page\(pages == 1 ? "" : "s")"
        return pages
    }
}
