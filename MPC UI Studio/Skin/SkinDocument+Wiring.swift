//
//  SkinDocument+Wiring.swift
//  MPC UI Studio
//
//  Editing a widget's handle remapping: the list of "input -> parameter" pairs that says which plugin
//  parameter each input of a component reads (Data is the main one; menus and overlays add more).
//

import Foundation

extension SkinDocument {

    private static func remapPath(_ node: SceneNode) -> JSONPath { node.path + [.key("handle remapping"), .key("map")] }

    private static func pair(_ key: String, _ value: String) -> JSON {
        .object(JSONObject(pairs: [("key", .string(key)), ("value", .string(value))]))
    }

    /// Handle remapping pairs as written on the node's entry: what each input of the component is wired to.
    func remapPairs(of node: SceneNode) -> [(key: String, value: String)] {
        guard let entry = entry(at: node.path) else { return [] }
        let map = entry["handle remapping"]?["map"]?.arrayValue ?? entry["map"]?.arrayValue ?? []
        return map.compactMap {
            guard let key = $0["key"]?.stringValue, let value = $0["value"]?.stringValue else { return nil }
            return (key, value)
        }
    }

    /// Every parameter the widget is wired to, the main one ("Data") first and without repeats.
    func wiredParameters(of node: SceneNode) -> [Int] {
        var result: [Int] = []
        func add(_ handle: String?) {
            if let handle, let index = ParameterTable.parameterIndex(of: handle), !result.contains(index) { result.append(index) }
        }
        add(node.handle)
        for pair in remapPairs(of: node) { add(pair.value) }
        if let entry = entry(at: node.path) {
            for handle in ComponentCapture.parameterHandles(in: [entry]) { add(handle) }
        }
        return result
    }

    /// Point one input of `node` at a parameter, adding the pair (and the remapping) when it is missing.
    func wire(_ node: SceneNode, input key: String, toParameter index: Int) {
        edit { tree in
            let path = Self.remapPath(node)
            let new = Self.pair(key, "Parameter \(index)")
            if var map = tree.value(at: path)?.arrayValue {
                if let i = map.firstIndex(where: { $0["key"]?.stringValue == key }) { map[i] = new } else { map.append(new) }
                tree.setValue(.array(map), at: path)
            } else {
                let remap = JSON.object(JSONObject(pairs: [("map", .array([new]))]))
                tree.setValue(remap, at: node.path + [.key("handle remapping")])
            }
        }
        // A combobox shows the choice names in its menu only when the page has them: take them from the plugin.
        if key == "Data", node.type.hasPrefix("studio combobox"), labels(forParameter: index) == nil,
           let p = params.parameter(at: index), p.isChoice, p.choices.count > 1 {
            setLabels(p.choices, forParameter: index)
        }
    }

    /// Remove one input's pair.
    func unwire(_ node: SceneNode, input key: String) {
        edit { tree in
            let path = Self.remapPath(node)
            guard var map = tree.value(at: path)?.arrayValue else { return }
            map.removeAll { $0["key"]?.stringValue == key }
            tree.setValue(.array(map), at: path)
        }
    }

    /// Replace the whole remapping list, as typed: handles and targets can be anything the MPC accepts
    /// (Parameter N, Parameter/Named/<name>, PageIndex, Local/..., IndexedEnabling/..., Invert/...).
    func setRemap(_ node: SceneNode, pairs: [(key: String, value: String)]) {
        edit { tree in
            let list = JSON.array(pairs.map { Self.pair($0.key, $0.value) })
            if tree.value(at: Self.remapPath(node)) != nil {
                tree.setValue(list, at: Self.remapPath(node))
            } else {
                tree.setValue(.object(JSONObject(pairs: [("map", list)])), at: node.path + [.key("handle remapping")])
            }
        }
    }

    // MARK: Show only when

    /// Show the widget only while choice parameter `parameter` equals `choice` (of `count` values):
    /// bounds version 2 with an IndexedEnabling handle in additionalInvalidatingHandles.
    func showOnly(_ node: SceneNode, whenParameter parameter: Int, equals choice: Int, of count: Int) {
        edit { tree in
            let bounds = node.path + [.key("bounds")]
            tree.setValue(.int(2), at: bounds + [.key("version")])
            tree.setValue(.string("Hide"), at: bounds + [.key("showWhenDataModelInvalid")])
            tree.setValue(.array([.string("IndexedEnabling/\(choice)/\(count)/Parameter \(parameter)")]),
                          at: bounds + [.key("additionalInvalidatingHandles")])
        }
    }

    func clearShowOnly(_ node: SceneNode) {
        edit { tree in
            let bounds = node.path + [.key("bounds")]
            _ = tree.removeValue(at: bounds + [.key("additionalInvalidatingHandles")])
            tree.setValue(.int(1), at: bounds + [.key("version")])
        }
    }

    /// The condition written by `showOnly`, if any.
    func showOnlyCondition(of node: SceneNode) -> (parameter: Int, choice: Int, count: Int)? {
        guard let handle = entry(at: node.path)?["bounds"]?["additionalInvalidatingHandles"]?.arrayValue?.first?.stringValue else { return nil }
        let parts = handle.split(separator: "/").map(String.init)
        guard parts.count >= 4, parts[0] == "IndexedEnabling", let choice = Int(parts[1]), let count = Int(parts[2]),
              let parameter = ParameterTable.parameterIndex(of: parts[3...].joined(separator: "/")) else { return nil }
        return (parameter, choice, count)
    }

    // MARK: Skin labels (replacementStrings)

    private static let labelsPath: JSONPath = [.key("pageData"), .key("replacementStrings")]

    /// The skin's own labels for a choice parameter, in value order; nil when the MPC shows the plugin's text.
    func labels(forParameter index: Int) -> [String]? {
        entry(at: Self.labelsPath)?.arrayValue?
            .first { $0["key"]?.stringValue == "Parameter \(index)" }?["value"]?.arrayValue?.compactMap(\.stringValue)
    }

    /// Set (or, with nil, remove) the labels for a parameter, as one undo step.
    func setLabels(_ labels: [String]?, forParameter index: Int) {
        edit { tree in
            var list = tree.value(at: Self.labelsPath)?.arrayValue ?? []
            list.removeAll { $0["key"]?.stringValue == "Parameter \(index)" }
            if let labels {
                list.append(.object(JSONObject(pairs: [("key", .string("Parameter \(index)")), ("value", .array(labels.map(JSON.string)))])))
                list.sort { ($0["key"]?.stringValue ?? "") < ($1["key"]?.stringValue ?? "") }
            }
            tree.setValue(.array(list), at: Self.labelsPath)
        }
    }
}
