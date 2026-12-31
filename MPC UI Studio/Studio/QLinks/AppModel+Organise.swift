//
//  AppModel+Organise.swift
//  MPC UI Studio
//
//  Organise by group, and telling the user what happened.
//

import Foundation

extension AppModel {

    func organise(_ items: [OrganiseItem], groupOrder: [String], rows: Bool, twins: PageOrganiser.TwinMode) {
        guard let skin else { return }
        switch skin.organise(items, groupOrder: groupOrder, rows: rows, twins: twins) {
        case .refused(let reason):
            statusMessage = reason
        case .organised(let groups, let pages, let newPages):
            var text = "Organised \(items.count) component\(items.count == 1 ? "" : "s") in \(groups) group\(groups == 1 ? "" : "s")"
            if pages > 1 { text += " on \(pages) pages" }
            if newPages > 0 { text += " (\(newPages) new sub-page\(newPages == 1 ? "" : "s"))" }
            statusMessage = text + ". The Q-Links follow the new places."
        }
    }
}
