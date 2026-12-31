//
//  AppModel+StageReadability.swift
//  MPC UI Studio
//
//  "Can I read it on stage?": bringing labels up to the stage minimums for size and contrast.
//

import AppKit
import Foundation

extension AppModel {

    /// Bring every touch-screen label up to the stage minimums: bigger text (the box grows with it,
    /// staying inside its Q-Link row) and a brighter colour from the theme where contrast is too low.
    /// One undo step. Shared labels are changed once and so change everywhere they are used.
    @discardableResult
    func fixStageReadability() -> (resized: Int, recoloured: Int) {
        guard let skin, skin.isEditable, !skin.file.isDesktop, skin.currentTab != nil else { return (0, 0) }
        skin.beginGesture()
        let (resized, recoloured) = applyStageFix(to: skin)
        skin.endGesture()
        statusMessage = resized + recoloured == 0
            ? "Everything already meets the stage minimums"
            : "Stage readability: \(resized) larger, \(recoloured) recoloured"
        return (resized, recoloured)
    }

    /// The colour a label is read against: the card, picture or segment painted under it, else the page.
    func colour(behind label: SceneNode, in skin: SkinDocument) -> RGBA {
        let page = RGBA.fromARGB(skin.currentTab?.backgroundColour) ?? theme.page
        return LabelBackdrop.colour(behind: label, in: skin.currentTab?.nodes ?? [], page: page) { path in
            skin.imageURL(path).flatMap(images.image(at:))
        }
    }

    /// The edits of `fixStageReadability` on the skin's current tab, without opening an undo step
    /// (the caller does), so Fix all can run it on every tab as one step.
    func applyStageFix(to skin: SkinDocument) -> (resized: Int, recoloured: Int) {
        guard let tab = skin.currentTab else { return (0, 0) }
        var resized = 0, recoloured = 0
        var seen = Set<String>()
        for node in tab.nodes where node.type == "Label" && !node.isContainer {
            // A shared label appears once per use; its definition only needs fixing once.
            if node.depth > 0, let shared = node.sharedDefinition, !seen.insert("\(shared)|\(node.path)").inserted { continue }
            let style = node.data["textStyle"]
            if let height = style?["font"]?["height"]?.doubleValue, height < stage.minTextPixels {
                skin.setData(at: [.key("textStyle"), .key("font"), .key("height")], .double(stage.minTextPixels), on: node)
                if skin.canMove(node) {
                    // The bigger box stays inside the label's slot (or its Q-Link row, off the grid).
                    let limit = node.depth == 0 ? SlotGrid.limit(for: node.rect, groups: tab.qlinkBounds) ?? tab.row(containing: node.rect) : tab.row(containing: node.rect)
                    let grown = StageFix.grownBox(node.rect, from: height, to: stage.minTextPixels, limit: limit)
                    if grown != node.rect { skin.setRect(id: node.id, to: grown) }
                }
                resized += 1
            }
            // The colour the text is read against: the card or segment under it, or the page where there is none.
            if let current = RGBA.fromARGB(style?["colour"]?.stringValue), current.a > 0.01,
               case let behind = colour(behind: node, in: skin),
               RGBA.contrast(current.over(behind), behind) < stage.minContrast,
               let better = theme.bestReadable(near: current, on: behind, required: stage.minContrast) {
                skin.setData(at: [.key("textStyle"), .key("colour")], .string(better.colour.argbString), on: node)
                recoloured += 1
            }
        }
        return (resized, recoloured)
    }
}
