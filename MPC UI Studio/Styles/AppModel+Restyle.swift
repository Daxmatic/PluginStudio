//
//  AppModel+Restyle.swift
//  MPC UI Studio
//
//  Redrawing widgets in another theme, from the record of which library item drew them.
//

import AppKit
import Foundation

extension AppModel {

    /// The Library item and setup that drew `node`, when Plugin Studio made it.
    func origin(of node: SceneNode, in skin: SkinDocument) -> (item: LibraryItem, setup: GeneratedOrigin)? {
        let paths = skin.entriesReplaced(bySwapping: node).compactMap { skin.tui.value(at: $0.path) }.flatMap { ComponentCapture.imagePaths(in: $0) }
        guard let setup = origins(for: skin).origin(forPaths: paths),
              let item = ComponentLibrary.items.first(where: { $0.id == setup.item }) else { return nil }
        return (item, setup)
    }

    /// How many of `nodes` Plugin Studio can draw again.
    func restylable(_ nodes: [SceneNode]) -> Int {
        guard let skin else { return 0 }
        return skin.componentTops(of: nodes).filter { !$0.isImported && origin(of: $0, in: skin) != nil }.count
    }

    /// Draw the selected widgets again in the current theme, keeping their parameter, position and size.
    /// Widgets that were not made by Plugin Studio's Library are left alone and counted.
    func restyle(_ nodes: [SceneNode]) {
        guard let skin, skin.isEditable else { return }
        let tops = skin.componentTops(of: nodes).filter { !$0.isImported }
        let targets = tops.filter { origin(of: $0, in: skin) != nil }
        guard !targets.isEmpty else {
            statusMessage = "None of the selection was made by the Library, so there is nothing to redraw"
            return
        }
        let result = swapAll(targets, fitToSlot: false) { node in
            guard let found = origin(of: node, in: skin) else { return }
            swapNow(node, with: found.item, matchSize: true, setup: found.setup)
        }
        let leftOut = tops.count - targets.count
        statusMessage = "Redrew \(result.swapped) widget\(result.swapped == 1 ? "" : "s") in \(theme.name)"
            + (leftOut + result.left > 0 ? "; left \(leftOut + result.left) alone" : "")
    }
}
