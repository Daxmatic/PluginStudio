//
//  AppModel+MovePage.swift
//  MPC UI Studio
//
//  Moving the selected components to another page, and telling the user what happened.
//

import Foundation

extension AppModel {

    func moveToPage(_ nodes: [SceneNode], page: SkinTab, placement: PageMove.Placement, moveAside: Bool = true) {
        guard let skin else { return }
        let label = "\(skin.keyLabel(of: page)) · \(page.name)"
        switch skin.moveToPage(nodes, to: page, placement: placement, moveAside: moveAside) {
        case .refused(let reason):
            statusMessage = reason
        case .moved(let result):
            var text = "Moved \(result.moved) component\(result.moved == 1 ? "" : "s") to \(label)"
            if result.copiedFrames { text += "; the page had no Q-Link areas, so it got this page's" }
            if result.movedAside > 0 { text += "; \(result.movedAside) already there moved aside to free slots" }
            if result.overlaps > 0 { text += "; \(result.overlaps) now sit\(result.overlaps == 1 ? "s" : "") on slots already in use" }
            if result.qlinkConflicts > 0 {
                text += "; \(result.qlinkConflicts) Q-Link\(result.qlinkConflicts == 1 ? "" : "s") on that page already edit something else and were left alone"
            }
            statusMessage = text
        }
    }
}

extension AppModel {

    func bringToCurrentPage(_ picks: [(tab: Int, nodeIDs: [String])]) {
        guard let skin else { return }
        let result = skin.bringToCurrentPage(picks)
        var text = "Brought \(result.moved) component\(result.moved == 1 ? "" : "s") to this page"
        if let problem = result.problems.first { text += "; \(problem)" }
        statusMessage = text
    }
}

extension AppModel {

    func matchTwins() {
        guard let skin, let match = skin.matchTwins() else { return }
        guard match.matched > 0 else {
            statusMessage = "Nothing on this page has a twin with the same size on another page"
            return
        }
        var text = "\(match.matched) component\(match.matched == 1 ? "" : "s") now sit\(match.matched == 1 ? "s" : "") where \(match.matched == 1 ? "its twin is" : "their twins are")"
        if match.movedAside > 0 { text += "; \(match.movedAside) without a twin moved aside" }
        if match.stuck > 0 { text += "; \(match.stuck) stayed where \(match.stuck == 1 ? "it was" : "they were"): no free slots" }
        statusMessage = text + ". The Q-Links follow."
    }
}
