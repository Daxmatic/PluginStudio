//
//  ParamsExport.swift
//  MPC UI Studio
//
//  A rough parameter list guessed from the widgets of a skin: one entry per "Parameter N" a widget reads, with a
//  name taken from the widget, a kind guessed from its type, and the skin's own choice names. It is a starting
//  point for params.json (ranges and defaults are placeholders), written as params-export.json.
//

import Foundation

enum ParamsExport {

    /// The export for every page of `skin`.
    static func make(from skin: SkinDocument) -> JSON {
        struct Guess {
            var name: String
            var kind: String
            var widgets: Set<String> = []
            var pages: [String] = []
        }
        var found: [Int: Guess] = [:]
        for tab in skin.tabs {
            for node in tab.nodes {
                guard let handle = node.handle, let index = ParameterTable.parameterIndex(of: handle) else { continue }
                var guess = found[index] ?? Guess(name: node.name, kind: kind(of: node))
                // A name that says more than "Value" or "Label" wins; a choice list wins over a number.
                if guess.name.isEmpty || guess.name == "Value" || guess.name == "Label" || guess.name == "Unnamed" { guess.name = node.name }
                if kind(of: node) == "choice" { guess.kind = "choice" }
                guess.widgets.insert(node.type)
                if !guess.pages.contains(tab.name) { guess.pages.append(tab.name) }
                found[index] = guess
            }
        }

        let entries: [JSON] = found.keys.sorted().map { index in
            let guess = found[index]!
            let choices = skin.labels(forParameter: index) ?? []
            let kind = choices.count >= 2 ? "choice" : guess.kind
            var pairs: [(String, JSON)] = [
                ("index", .int(index)),
                ("name", .string(guess.name)),
                ("kind", .string(kind)),
                ("unit", .string(""))
            ]
            switch kind {
            case "choice":
                pairs += [("min", .int(0)), ("max", .int(max(choices.count - 1, 1))), ("default", .int(0)),
                          ("choices", .array(choices.map(JSON.string)))]
            case "bool":
                pairs += [("min", .int(0)), ("max", .int(1)), ("default", .int(0))]
            default:
                pairs += [("min", .int(0)), ("max", .int(1)), ("default", .double(0.5))]
            }
            pairs += [("widgets", .array(guess.widgets.sorted().map(JSON.string))),
                      ("pages", .array(guess.pages.map(JSON.string)))]
            return .object(JSONObject(pairs: pairs))
        }
        return .object(JSONObject(pairs: [
            ("version", .int(1)),
            ("note", .string("Guessed from the skin by Plugin Studio. Check names, ranges, units and defaults before using it.")),
            ("params", .array(entries))
        ]))
    }

    /// Write params-export.json into the project folder and return its URL.
    @discardableResult
    static func write(from skin: SkinDocument, to project: URL) throws -> URL {
        let url = project.appending(path: "params-export.json")
        try Data(JSONWriter.string(make(from: skin), trailingNewline: true).utf8).write(to: url, options: .atomic)
        return url
    }

    private static func kind(of node: SceneNode) -> String {
        switch node.category {
        case .button: "bool"
        case .display where node.type.contains("ComboBox"): "choice"
        case .overlay: "choice"
        default: "float"
        }
    }
}
