//
//  AppModel+SharedFit.swift
//  MPC UI Studio
//
//  Fitting a shared component (an instance of a local definition) to its slot. Its parts sit at fixed
//  positions inside the definition, so making the instance smaller would only clip them: the definition is
//  resized instead, and with it every use of the component. Its parts are laid out again by the SDK's card
//  rules (CardLayout).
//

import CoreGraphics
import Foundation

extension AppModel {

    /// Resize the definition `instance` uses so the instance becomes `size`, and give every use of it that size,
    /// each keeping its centre. One undo step. Returns how many uses changed and what the layout could not meet,
    /// or nil when it can't be done.
    @discardableResult
    func resizeSharedComponent(_ instance: SceneNode, to size: CGSize) -> (uses: Int, problems: [String])? {
        guard let skin, skin.isEditable, instance.isContainer, !instance.isImported else { return nil }
        let key = instance.type
        let old = instance.rect.size
        let folder = skin.folder
        var tree = skin.tui
        guard let resized = TouchFit.resizeDefinition(key, in: &tree, from: old, to: size,
                                                      picture: { try? Data(contentsOf: folder.appending(path: $0)) }) else { return nil }
        // Every use of the definition, on every page, takes the new size about its own centre.
        var uses = 0
        for tab in skin.tabs {
            for node in tab.nodes where node.isContainer && node.type == key && !node.isImported && skin.canMove(node) {
                let path = node.path + [.key("bounds"), .key("bounds")]
                guard let text = tree.value(at: path)?.stringValue, var local = RectString.parse(text) else { continue }
                let scaled = CGSize(width: (node.rect.width * size.width / old.width).rounded(),
                                    height: (node.rect.height * size.height / old.height).rounded())
                local.origin.x += ((node.rect.width - scaled.width) / 2).rounded()
                local.origin.y += ((node.rect.height - scaled.height) / 2).rounded()
                local.size = scaled
                tree.setValue(.string(RectString.format(local)), at: path)
                uses += 1
            }
        }
        do {
            try AssetWriter.write(resized.assets, into: folder)
        } catch {
            lastError = "Couldn't save the resized pictures: \(error.localizedDescription)"
            return nil
        }
        images.invalidate()
        skin.edit { $0 = tree }
        return (uses, resized.problems)
    }

    /// Lay out again, at their current size, the cards on the page whose parts break the card rules (a part
    /// outside its card, or parts for different parameters on top of each other). One undo step.
    @discardableResult
    func layOutCardsOnPage() -> Int {
        guard let skin, skin.isEditable, let tab = skin.currentTab else { return 0 }
        let cards = SkinLinter.cardsBreakingLayout(in: tab)
        var done = Set<String>(), problems: [String] = []
        let mark = skin.undoMark
        for card in cards where !done.contains(card.type) {
            // Re-read: an earlier definition may share pictures; the instance itself is unchanged in size.
            guard let now = skin.node(id: card.id), let result = resizeSharedComponent(now, to: now.rect.size) else { continue }
            done.insert(card.type)
            problems += result.problems
        }
        skin.collapseUndo(since: mark)
        let n = done.count
        statusMessage = n == 0 ? "No card on this page can be laid out again (imported or locked)"
            : "Laid out \(n) card design\(n == 1 ? "" : "s") by the SDK rules" + Self.problemNote(problems)
        return n
    }

    /// "; still to check: …" for a status line, or "" when there is nothing.
    nonisolated static func problemNote(_ problems: [String]) -> String {
        guard let first = problems.first else { return "" }
        return problems.count == 1 ? "; still to check: \(first)" : "; still to check: \(first) (and \(problems.count - 1) more)"
    }
}
