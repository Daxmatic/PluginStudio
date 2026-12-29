//
//  AppModel+SharedFit.swift
//  MPC UI Studio
//
//  Fitting a shared component (an instance of a local definition) to its slot. Its parts sit at fixed
//  positions inside the definition, so making the instance smaller would only clip them: the definition is
//  resized instead, and with it every use of the component.
//

import CoreGraphics
import Foundation

extension AppModel {

    /// Resize the definition `instance` uses so the instance becomes `size`, and give every use of it that size,
    /// each keeping its centre. One undo step. Returns how many uses changed, or nil when it can't be done.
    @discardableResult
    func resizeSharedComponent(_ instance: SceneNode, to size: CGSize) -> Int? {
        guard let skin, skin.isEditable, instance.isContainer, !instance.isImported else { return nil }
        let key = instance.type
        let old = instance.rect.size
        let folder = skin.folder
        var tree = skin.tui
        guard let assets = TouchFit.resizeDefinition(key, in: &tree, from: old, to: size,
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
            try AssetWriter.write(assets, into: folder)
        } catch {
            lastError = "Couldn't save the resized pictures: \(error.localizedDescription)"
            return nil
        }
        images.invalidate()
        skin.edit { $0 = tree }
        return uses
    }
}
