//
//  MenuOverlayHandles.swift
//  MPC UI Studio
//
//  A control opens its menu overlay with a "Show Overlay" action. The SDK writes that action with the handle
//  "Data"; the MPC then shows the list with the current choice ticked but without any names, because the
//  overlay cannot trace "Data" back to the control's "Parameter N" and its replacementStrings. Akai's own skins
//  leave the action's handle empty, so the overlay takes the control's handles as they are. This writes every
//  menu overlay action that way, for skins saved by the Studio and for the SDK's build output.
//

import Foundation

nonisolated enum MenuOverlayHandles {

    /// `tree` with every "Show Overlay" action that opens a menu overlay given an empty handle, and how many changed.
    static func fixed(_ tree: JSON) -> (tree: JSON, changed: Int) {
        guard let pageData = tree["pageData"] else { return (tree, 0) }
        let definitions = SkinScene.localDefinitions(pageData).mapValues(\.value)
        func opensMenu(_ key: String) -> Bool {
            if let definition = definitions[key] {
                return (definition["componentsData"]?.arrayValue ?? []).contains { $0["componentData"]?["type"]?.stringValue == "MenuOverlay" }
            }
            // An imported overlay: judge it by its name, like the MPC's own "menu overlay".
            return key.lowercased().contains("menu overlay")
        }
        var changed = 0
        func walk(_ json: JSON) -> JSON {
            switch json {
            case .array(let items):
                return .array(items.map(walk))
            case .object(var object):
                let isShowOverlay = object.members.contains { $0.key == "handler" && $0.value.stringValue == "Show Overlay" }
                if isShowOverlay,
                   let overlay = object.members.first(where: { $0.key == "additionalData" })?.value.stringValue, opensMenu(overlay),
                   let i = object.members.firstIndex(where: { $0.key == "handleName" }), object.members[i].value.stringValue != "" {
                    object.members[i].value = .string("")
                    changed += 1
                }
                for i in object.members.indices { object.members[i].value = walk(object.members[i].value) }
                return .object(object)
            default:
                return json
            }
        }
        let result = walk(tree)
        return (result, changed)
    }

    /// Rewrite a TUI.json file in place when it has menu actions to fix. Returns how many changed.
    @discardableResult
    static func fix(fileAt url: URL) throws -> Int {
        let tree = try JSONParser.parse(Data(contentsOf: url))
        let result = fixed(tree)
        guard result.changed > 0 else { return 0 }
        try JSONWriter.data(result.tree, trailingNewline: true).write(to: url, options: .atomic)
        return result.changed
    }
}
