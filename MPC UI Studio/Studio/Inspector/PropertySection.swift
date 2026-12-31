//
//  PropertySection.swift
//  MPC UI Studio
//
//  Every editable key of a widget's data, with an editor that suits its type.
//

import SwiftUI

struct PropertySection: View {
    let skin: SkinDocument
    let node: SceneNode

    private static let enums: [String: [String]] = [
        "dragOrientation": ["Horizontal", "Vertical", "AbsoluteRotaryKnob"],
        "polarity": ["UniPolar", "BiPolar"],
        "direction": ["Vertical", "Horizontal"],
        "revealType": ["Normal", "Inverted", "Bipolar"],
        "gestureBehaviour": ["Instant", "Hold"]
    ]
    private static let readOnly: Set<String> = ["version", "knobType", "sliderType", "imageType", "overlayType"]
    private static let imageKeys: Set<String> = ["filmStrip", "image", "onImage", "offImage", "thumbImage", "revealedImage", "foregroundImage", "backgroundImage"]

    var body: some View {
        let members = uniqueMembers()
        if !members.isEmpty {
            SectionBox("Widget") {
                ForEach(members, id: \.key) { member in row(member.key, member.value) }
            }
        }
    }

    private func uniqueMembers() -> [JSONObject.Member] {
        var seen = Set<String>()
        return (node.data.objectValue?.members ?? []).filter { !Self.readOnly.contains($0.key) && seen.insert($0.key).inserted }
    }

    @ViewBuilder
    private func row(_ key: String, _ value: JSON) -> some View {
        switch value {
        case .bool(let b):
            Toggle(label(key), isOn: Binding(get: { b }, set: { skin.setData(key, .bool($0), on: node) }))
        case .number:
            LabeledContent(label(key)) {
                TextField(key, value: Binding(get: { value.doubleValue ?? 0 }, set: { skin.setData(key, number($0, like: value), on: node) }),
                          format: .number.precision(.fractionLength(0...3)))
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 90).monospacedDigit()
            }
        case .string(let s):
            stringRow(key, s)
        case .object where key == "textStyle":
            TextStyleEditor(skin: skin, node: node, style: value)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func stringRow(_ key: String, _ s: String) -> some View {
        if key == "type", node.type == "Label" {
            Picker("Shows", selection: Binding(get: { s }, set: { skin.setData(key, .string($0), on: node) })) {
                Text("Name").tag("Name"); Text("Value").tag("Value"); Text("Fixed text").tag("Text")
            }
        } else if let options = Self.enums[key] {
            Picker(label(key), selection: Binding(get: { s }, set: { skin.setData(key, .string($0), on: node) })) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
        } else if key.lowercased().hasSuffix("colour") {
            ColourField(id: "\(node.id).\(key)", title: label(key),
                        read: { RGBA.fromARGB(node.data[key]?.stringValue) ?? RGBA(0x000000) },
                        write: { skin.setData(key, .string($0.argbString), on: node) })
        } else if Self.imageKeys.contains(key) {
            ImagePickerRow(skin: skin, title: label(key), current: s) { skin.setData(key, .string($0), on: node) }
        } else {
            LabeledContent(label(key)) {
                TextField(key, text: Binding(get: { s }, set: { skin.setData(key, .string($0), on: node) }))
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    /// Keep integers as integers so the JSON stays faithful to the MPC's types.
    private func number(_ v: Double, like old: JSON) -> JSON {
        if case .number(let raw) = old, !raw.contains("."), !raw.lowercased().contains("e") { return .int(Int(v.rounded())) }
        return .double(v)
    }

    private func label(_ key: String) -> String {
        // "numButtonsInGroup" → "Num buttons in group"
        var out = ""
        for (i, ch) in key.enumerated() {
            if ch.isUppercase, i > 0 { out += " " + ch.lowercased() } else { out += i == 0 ? ch.uppercased() : String(ch) }
        }
        return out
    }
}
