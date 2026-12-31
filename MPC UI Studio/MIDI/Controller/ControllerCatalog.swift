//
//  ControllerCatalog.swift
//  MPC UI Studio
//
//  What the editor offers: action and light categories with their ranges, so
//  a row can be edited as "category + number/name" and turned back into the
//  model's enums. Pure data, no UI.
//

import Foundation

// MARK: - Action categories

nonisolated enum ActionCategory: String, CaseIterable, Identifiable, Sendable {
    case transport
    case mpcPad, qlinkKnob, qlinkEndless, trackMute
    case trackVolume, trackPan, trackSolo, trackRecArm
    case namedButton

    var id: String { rawValue }

    var title: String {
        switch self {
        case .transport: "Transport & edit"
        case .mpcPad: "MPC pad"
        case .qlinkKnob: "Q-Link (knob or fader)"
        case .qlinkEndless: "Q-Link (endless encoder)"
        case .trackMute: "Track mute"
        case .trackVolume: "Track volume"
        case .trackPan: "Track pan"
        case .trackSolo: "Track solo"
        case .trackRecArm: "Track rec arm"
        case .namedButton: "MPC button"
        }
    }

    var group: String {
        switch self {
        case .transport: "Transport"
        case .mpcPad, .qlinkKnob, .qlinkEndless: "Pads and Q-Links"
        case .trackMute, .trackVolume, .trackPan, .trackSolo, .trackRecArm: "Mixer"
        case .namedButton: "Buttons"
        }
    }

    /// Range of the number the category takes, or nil when it takes none.
    var numberRange: ClosedRange<Int>? {
        switch self {
        case .mpcPad, .qlinkKnob, .qlinkEndless: 1...16
        case .trackMute, .trackVolume, .trackPan, .trackSolo, .trackRecArm: 1...128
        case .transport, .namedButton: nil
        }
    }

    var numberLabel: String {
        switch self {
        case .mpcPad: "Pad"
        case .qlinkKnob, .qlinkEndless: "Q-Link"
        default: "Track"
        }
    }

    /// Categories shown in a picker, in order, grouped.
    static var groups: [(title: String, items: [ActionCategory])] {
        var out: [(String, [ActionCategory])] = []
        for category in allCases {
            if let i = out.firstIndex(where: { $0.0 == category.group }) { out[i].1.append(category) }
            else { out.append((category.group, [category])) }
        }
        return out
    }
}

extension ControllerAction {
    var category: ActionCategory {
        switch self {
        case .transport: .transport
        case .mpcPad: .mpcPad
        case .qlinkAbsolute: .qlinkKnob
        case .qlinkRelative: .qlinkEndless
        case .trackMute: .trackMute
        case .trackVolume: .trackVolume
        case .trackPan: .trackPan
        case .trackSolo: .trackSolo
        case .trackRecArm: .trackRecArm
        case .control: .namedButton
        }
    }

    var number: Int? {
        switch self {
        case .mpcPad(let n), .qlinkAbsolute(let n), .qlinkRelative(let n), .trackMute(let n),
             .trackVolume(let n), .trackPan(let n), .trackSolo(let n), .trackRecArm(let n): n
        case .control, .transport: nil
        }
    }

    var transport: Transport? { if case .transport(let t) = self { t } else { nil } }
    var controlName: String? { if case .control(let c) = self { c } else { nil } }

    /// An action of `category`, keeping the number (clamped into the new range) of the old one where it makes sense.
    static func make(_ category: ActionCategory, keeping old: ControllerAction? = nil) -> ControllerAction {
        let range = category.numberRange
        let n = min(max(old?.number ?? 1, range?.lowerBound ?? 1), range?.upperBound ?? 1)
        switch category {
        case .transport: return .transport(old?.transport ?? .play)
        case .mpcPad: return .mpcPad(n)
        case .qlinkKnob: return .qlinkAbsolute(n)
        case .qlinkEndless: return .qlinkRelative(n)
        case .trackMute: return .trackMute(n)
        case .trackVolume: return .trackVolume(n)
        case .trackPan: return .trackPan(n)
        case .trackSolo: return .trackSolo(n)
        case .trackRecArm: return .trackRecArm(n)
        case .namedButton: return .control(old?.controlName ?? "Tap Tempo")
        }
    }

    /// The same category with another number.
    func settingNumber(_ n: Int) -> ControllerAction {
        guard let range = category.numberRange else { return self }
        let clamped = min(max(n, range.lowerBound), range.upperBound)
        switch self {
        case .mpcPad: return .mpcPad(clamped)
        case .qlinkAbsolute: return .qlinkAbsolute(clamped)
        case .qlinkRelative: return .qlinkRelative(clamped)
        case .trackMute: return .trackMute(clamped)
        case .trackVolume: return .trackVolume(clamped)
        case .trackPan: return .trackPan(clamped)
        case .trackSolo: return .trackSolo(clamped)
        case .trackRecArm: return .trackRecArm(clamped)
        default: return self
        }
    }
}

// MARK: - Light categories

nonisolated enum LEDCategory: String, CaseIterable, Identifiable, Sendable {
    case playing, recording, overdubbing, loop, metronome, quantise
    case trackMute, trackSolo, trackRecArm

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playing: "Playing"
        case .recording: "Recording"
        case .overdubbing: "Overdubbing"
        case .loop: "Loop on"
        case .metronome: "Metronome on"
        case .quantise: "Quantise on"
        case .trackMute: "Track muted"
        case .trackSolo: "Track solo"
        case .trackRecArm: "Track rec armed"
        }
    }

    var hasTrack: Bool { self == .trackMute || self == .trackSolo || self == .trackRecArm }
}

extension LEDState {
    var category: LEDCategory {
        switch self {
        case .playing: .playing
        case .recording: .recording
        case .overdubbing: .overdubbing
        case .loop: .loop
        case .metronome: .metronome
        case .quantise: .quantise
        case .trackMute: .trackMute
        case .trackSolo: .trackSolo
        case .trackRecArm: .trackRecArm
        }
    }

    var track: Int? {
        switch self {
        case .trackMute(let n), .trackSolo(let n), .trackRecArm(let n): n
        default: nil
        }
    }

    static func make(_ category: LEDCategory, track: Int = 1) -> LEDState {
        let n = min(max(track, 1), 128)
        switch category {
        case .playing: return .playing
        case .recording: return .recording
        case .overdubbing: return .overdubbing
        case .loop: return .loop
        case .metronome: return .metronome
        case .quantise: return .quantise
        case .trackMute: return .trackMute(n)
        case .trackSolo: return .trackSolo(n)
        case .trackRecArm: return .trackRecArm(n)
        }
    }
}

// MARK: - Port names as one text field

extension ControllerPort {
    /// The names as the user types them: comma-separated, exactly as stored (the generator trims).
    var nameList: String {
        get { names.joined(separator: ",") }
        set { names = newValue.components(separatedBy: ",") }
    }
}

// MARK: - Named buttons, sorted by kind

extension ControllerAction {
    /// The MPC's named buttons grouped by what they are, so a long list reads as an overview.
    /// Every name in `controlNames` appears in exactly one group.
    static let buttonGroups: [(title: String, names: [String])] = [
        ("Modes and screens", [
            "Step Seq", "Next Seq", "Track Edit", "Track Mix", "Seq Edit", "Sample Edit", "Song", "Project", "Sequence",
            "Program", "Sample", "Browser", "Screen", "Sampler", "Matrix", "Mode", "Sounds", "Arrange", "Grid", "Mix",
            "Tracks", "Outputs", "Returns", "SubMixes", "Track Mixer", "Pad Mixer", "Pad Perform", "Pad Scene",
            "Pad Parameter", "Pad Assign", "Track FX", "Favorites", "Stem", "Chop", "Key Ranges",
        ]),
        ("Edit and utility", [
            "Undo", "Copy", "Erase", "Save", "No Filter", "Tap Tempo", "Zoom", "Tune", "Quantize", "TC", "Metronome",
            "Loop On", "Pre/Post", "USB Select", "Mic/Speaker", "Rec to Arrange", "Automation", "Global Automation",
            "Read/Write",
        ]),
        ("Performance", [
            "Pad Mute", "Arp", "Arp Latch", "Chord", "Sixteen Level", "Touch FX", "XYFX", "4x4 XY Pads", "Touch Strip",
            "Strip", "XYFX X-Axis", "XYFX Y-Axis", "Crossfader", "Assignable Control",
        ]),
        ("Tracks and instances", [
            "Track Mute", "Track Select", "Track -", "Track +", "Program Select", "Sample Select", "Sample Start",
            "Sample End", "Rec Arm", "Mute", "Solo", "Instance Prev", "Instance Next", "Instance Solo", "Instance Mute",
        ]),
        ("Keypad", ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-/+", "Enter", "Numeric Entry"]),
        ("Q-Link buttons", ["Q-Links"] + (1...17).map { "Q-Link \($0)" }),
        ("Pad buttons", (1...16).map { "Pad \($0)" }),
    ]

    /// Q-Link knobs and endless encoders share one slot: a Q-Link is either one or the other.
    var slot: ControllerAction {
        if case .qlinkRelative(let n) = self { return .qlinkAbsolute(n) }
        return self
    }
}
