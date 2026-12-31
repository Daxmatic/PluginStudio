//
//  SkinDocument+Definitions.swift
//  MPC UI Studio
//
//  Renaming a shared component (a definition): its key and every place that uses it change together.
//

import Foundation

extension SkinDocument {

    /// The definition keys already in use.
    var definitionKeys: Set<String> {
        Set(tui["pageData"].map(SkinScene.localDefinitions)?.keys.map { $0 } ?? [])
    }

    /// Whether `key` is free for a definition (or already `current`).
    func canNameDefinition(_ key: String, replacing current: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && (trimmed == current || !definitionKeys.contains(trimmed))
    }

    /// Give the shared component `old` the name `new`, in its definition and in every entry that uses it, as one
    /// undo step. Returns false and changes nothing when `new` is empty or taken.
    @discardableResult
    func renameDefinition(_ old: String, to new: String) -> Bool {
        let name = new.trimmingCharacters(in: .whitespaces)
        guard isEditable, name != old, canNameDefinition(name, replacing: old), definitionKeys.contains(old) else { return false }
        edit { tree in
            tree = Self.renamingType(old, to: name, in: tree, inDefinitionList: false)
        }
        return true
    }

    private static func renamingType(_ old: String, to new: String, in json: JSON, inDefinitionList: Bool) -> JSON {
        switch json {
        case .array(let items):
            return .array(items.map { renamingType(old, to: new, in: $0, inDefinitionList: inDefinitionList) })
        case .object(var object):
            for i in object.members.indices {
                let member = object.members[i]
                switch (member.key, member.value) {
                case ("type", .string(let text)) where text == old:
                    object.members[i].value = .string(new)           // an entry that uses the component
                case ("key", .string(let text)) where inDefinitionList && text == old:
                    object.members[i].value = .string(new)           // the definition itself
                default:
                    object.members[i].value = renamingType(old, to: new, in: member.value,
                                                           inDefinitionList: inDefinitionList || member.key == "localComponentDefinitions")
                }
            }
            return .object(object)
        default:
            return json
        }
    }
}
