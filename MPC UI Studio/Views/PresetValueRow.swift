//
//  PresetValueRow.swift
//  MPC UI Studio
//
//  One parameter value of a preset, edited the way its kind suits: a switch, a choice, or a number in range.
//

import SwiftUI

struct PresetValueRow: View {
    /// The parameter, when the plugin has one with this id.
    let parameter: PluginParameter?
    let id: String
    @Binding var value: JSON
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(parameter?.name ?? id).lineLimit(1)
                if parameter != nil { Text(id).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                else { Text("not a parameter of this plugin").font(.caption2).foregroundStyle(.orange) }
            }
            Spacer(minLength: 4)
            control
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless).help("Stop setting this parameter in this preset")
        }
    }

    @ViewBuilder
    private var control: some View {
        if let parameter, parameter.isChoice, !parameter.choices.isEmpty {
            Picker(parameter.name, selection: Binding(
                get: { choiceLabel(parameter) },
                set: { value = .string($0) })) {
                ForEach(parameter.choices, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().fixedSize()
        } else if parameter?.kind == .bool {
            Toggle(parameter?.name ?? id, isOn: Binding(
                get: { value.boolValue ?? ((value.doubleValue ?? 0) != 0) },
                set: { value = .bool($0) }))
                .labelsHidden()
        } else {
            numberControl
        }
    }

    private var numberControl: some View {
        HStack(spacing: 6) {
            if let lo = parameter?.minValue, let hi = parameter?.maxValue, hi > lo {
                Slider(value: Binding(get: { value.doubleValue ?? lo }, set: { set($0) }), in: lo...hi)
                    .frame(minWidth: 70, maxWidth: 110)
            }
            TextField(id, value: Binding(get: { value.doubleValue ?? 0 }, set: { set($0) }),
                      format: .number.precision(.fractionLength(0...3)))
                .textFieldStyle(.roundedBorder).frame(width: 70).monospacedDigit()
        }
    }

    /// Whole numbers stay whole for integer parameters.
    private func set(_ number: Double) {
        let clamped = parameter.flatMap { p -> Double? in
            guard let lo = p.minValue, let hi = p.maxValue else { return nil }
            return min(hi, max(lo, number))
        } ?? number
        value = parameter?.kind == .int ? .int(Int(clamped.rounded())) : .double(clamped)
    }

    /// A choice may be written as its label or as its number; show it as the label.
    private func choiceLabel(_ parameter: PluginParameter) -> String {
        if let text = value.stringValue { return text }
        if let n = value.intValue, parameter.choices.indices.contains(n) { return parameter.choices[n] }
        return parameter.choices.first ?? ""
    }
}
