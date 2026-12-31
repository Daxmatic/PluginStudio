//
//  ControllerModel.swift
//  MPC UI Studio
//
//  A controller project: one MIDI controller described as data. The generator
//  (ControllerGenerator) turns it into the `.ini` + `.lua` pair an MPC reads.
//
//  Everything here is plain value data so it can be saved as JSON, edited in
//  the UI and tested without MPC or any hardware.
//

import Foundation

// MARK: - MIDI trigger

/// A note or CC that a control on the device sends (or that an LED listens to).
nonisolated struct MIDITrigger: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case note, cc

        var title: String { self == .note ? "Note" : "CC" }
    }

    var kind: Kind
    /// The channel as printed on the device: 1…16. The script uses it zero-based.
    var channel: Int
    var number: Int

    init(kind: Kind, channel: Int = 1, number: Int) {
        self.kind = kind
        self.channel = channel
        self.number = number
    }

    var isValid: Bool { (1...16).contains(channel) && (0...127).contains(number) }
    var zeroBasedChannel: Int { channel - 1 }
    var summary: String { "\(kind.title) \(number) · ch \(channel)" }
}

// MARK: - Actions

/// What a control does on the MPC.
///
/// Two families, as the SDK describes them:
///  • direct: MPC itself routes the MIDI (pads, Q-Links, track mutes, named
///    buttons): lowest latency, no Lua handler needed;
///  • script: the generated Lua handler calls the MPC (transport, mixer, …).
nonisolated enum ControllerAction: Hashable, Sendable {
    enum Transport: String, CaseIterable, Sendable {
        case play, playStart, stop, record, overdub, recordOff
        case loop, metronome, quantise, undo, redo
        case toBeginning, stepBack, stepForward, barBack, barForward

        var title: String {
            switch self {
            case .play: "Play / pause"
            case .playStart: "Play from start"
            case .stop: "Stop"
            case .record: "Record"
            case .overdub: "Overdub"
            case .recordOff: "Record off"
            case .loop: "Loop on/off"
            case .metronome: "Metronome on/off"
            case .quantise: "Quantise on/off"
            case .undo: "Undo"
            case .redo: "Redo"
            case .toBeginning: "Jump to beginning"
            case .stepBack: "Step back"
            case .stepForward: "Step forward"
            case .barBack: "Bar back"
            case .barForward: "Bar forward"
            }
        }

        /// The MPC statement (only functions from the API reference).
        var lua: String {
            switch self {
            case .play: "mpc.sequencer.TogglePlay();"
            case .playStart: "mpc.sequencer.TogglePlayStart();"
            case .stop: "mpc.sequencer.Stop();"
            case .record: "mpc.sequencer.Record();"
            case .overdub: "mpc.sequencer.Overdub();"
            case .recordOff: "mpc.sequencer.RecordOff();"
            case .loop: "mpc.sequencer.Loop.value = not mpc.sequencer.Loop.value;"
            case .metronome: "mpc.sequencer.MetronomeEnabled.value = not mpc.sequencer.MetronomeEnabled.value;"
            case .quantise: "mpc.sequencer.quantiser.Enabled.value = not mpc.sequencer.quantiser.Enabled.value;"
            case .undo: "mpc.commandManager.Undo();"
            case .redo: "mpc.commandManager.Redo();"
            case .toBeginning: "mpc.sequencer.JumpToBeginning();"
            case .stepBack: "mpc.sequencer.StepBack();"
            case .stepForward: "mpc.sequencer.StepForward();"
            case .barBack: "mpc.sequencer.BarBack();"
            case .barForward: "mpc.sequencer.BarForward();"
            }
        }
    }

    // Direct
    /// Physical MPC pad position 0-based in the SDK; shown here 1…16 (1 = bottom-left).
    case mpcPad(Int)
    case qlinkAbsolute(Int)      // 1…16, a knob or fader sending 0…127
    case qlinkRelative(Int)      // 1…16, an endless encoder (two's complement)
    case trackMute(Int)          // 1…128, a note toggling the mute
    case control(String)         // a named MPC button, see `controlNames`

    // Script
    case transport(Transport)
    case trackVolume(Int)        // 1…128
    case trackPan(Int)
    case trackSolo(Int)
    case trackRecArm(Int)

    var isDirect: Bool {
        switch self {
        case .mpcPad, .qlinkAbsolute, .qlinkRelative, .trackMute, .control: true
        default: false
        }
    }

    /// Value actions read the 0…127 CC value (faders, knobs); the rest are presses.
    var isContinuous: Bool {
        switch self {
        case .trackVolume, .trackPan, .qlinkAbsolute, .qlinkRelative: true
        default: false
        }
    }

    /// Which message types the action can be bound to.
    var allowedKinds: [MIDITrigger.Kind] {
        switch self {
        case .mpcPad, .trackMute: [.note]
        case .qlinkAbsolute, .qlinkRelative, .trackVolume, .trackPan: [.cc]
        case .control, .transport, .trackSolo, .trackRecArm: [.note, .cc]
        }
    }

    var title: String {
        switch self {
        case .mpcPad(let n): "MPC pad \(n)"
        case .qlinkAbsolute(let n): "Q-Link \(n) (knob)"
        case .qlinkRelative(let n): "Q-Link \(n) (endless)"
        case .trackMute(let n): "Track \(n) mute"
        case .control(let name): name
        case .transport(let t): t.title
        case .trackVolume(let n): "Track \(n) volume"
        case .trackPan(let n): "Track \(n) pan"
        case .trackSolo(let n): "Track \(n) solo"
        case .trackRecArm(let n): "Track \(n) rec arm"
        }
    }

    /// Whether the numbered part is inside what MPC accepts.
    var isInRange: Bool {
        switch self {
        case .mpcPad(let n), .qlinkAbsolute(let n), .qlinkRelative(let n): (1...16).contains(n)
        case .trackMute(let n), .trackVolume(let n), .trackPan(let n), .trackSolo(let n), .trackRecArm(let n): (1...128).contains(n)
        case .control(let name): Self.controlNames.contains(name)
        case .transport: true
        }
    }

    /// Valid `controlKey` strings of `mappings.controlSurface` (api-reference, "Control names").
    static let controlNames: [String] = [
        "Step Seq", "Next Seq", "Track Mute", "Pad Assign", "Track Edit", "Track Mix", "Seq Edit", "Sample Edit",
        "Song", "Project", "Sequence", "Program", "Sample", "No Filter", "Browser", "Undo", "Tap Tempo",
        "1", "2", "3", "4", "5", "6", "7", "8", "9", "-/+", "0", "Enter", "Numeric Entry", "Erase",
        "Instance Prev", "Instance Next", "Instance Solo", "Instance Mute",
        "Q-Link 1", "Q-Link 2", "Q-Link 3", "Q-Link 4", "Q-Link 5", "Q-Link 6", "Q-Link 7", "Q-Link 8",
        "Q-Link 9", "Q-Link 10", "Q-Link 11", "Q-Link 12", "Q-Link 13", "Q-Link 14", "Q-Link 15", "Q-Link 16",
        "Pad 1", "Pad 2", "Pad 3", "Pad 4", "Pad 5", "Pad 6", "Pad 7", "Pad 8",
        "Pad 9", "Pad 10", "Pad 11", "Pad 12", "Pad 13", "Pad 14", "Pad 15", "Pad 16",
        "Copy", "XYFX X-Axis", "XYFX Y-Axis", "Rec Arm", "Read/Write", "Mute", "Solo", "Pad Scene", "Pad Parameter",
        "Screen", "Sampler", "XYFX", "Pad Perform", "Pad Mixer", "Track Mixer", "TC", "Mix", "Tracks", "Outputs",
        "Returns", "SubMixes", "Track -", "Track +", "Q-Links", "Track FX", "USB Select", "Pre/Post", "Favorites",
        "Matrix", "Stem", "Chop", "Q-Link 17", "Pad Mute", "Touch Strip", "Mode", "Quantize", "Zoom", "Tune",
        "Track Select", "Program Select", "Sample Select", "Sample Start", "Sample End", "Strip", "Sounds",
        "Arrange", "Loop On", "Mic/Speaker", "Rec to Arrange", "Metronome", "Touch FX", "Grid", "Arp", "Arp Latch",
        "Chord", "Automation", "Sixteen Level", "Global Automation", "Assignable Control", "4x4 XY Pads", "Save",
        "Key Ranges", "Crossfader",
    ]
}

extension ControllerAction: Codable {
    /// Stable text form used in the saved file: "pad:3", "transport:play", "control:Tap Tempo".
    var key: String {
        switch self {
        case .mpcPad(let n): "pad:\(n)"
        case .qlinkAbsolute(let n): "qlink:\(n)"
        case .qlinkRelative(let n): "qlinkEndless:\(n)"
        case .trackMute(let n): "trackMute:\(n)"
        case .control(let name): "control:\(name)"
        case .transport(let t): "transport:\(t.rawValue)"
        case .trackVolume(let n): "trackVolume:\(n)"
        case .trackPan(let n): "trackPan:\(n)"
        case .trackSolo(let n): "trackSolo:\(n)"
        case .trackRecArm(let n): "trackRecArm:\(n)"
        }
    }

    init?(key: String) {
        guard let colon = key.firstIndex(of: ":") else { return nil }
        let head = String(key[..<colon]), tail = String(key[key.index(after: colon)...])
        let number = Int(tail)
        switch head {
        case "pad": guard let number else { return nil }; self = .mpcPad(number)
        case "qlink": guard let number else { return nil }; self = .qlinkAbsolute(number)
        case "qlinkEndless": guard let number else { return nil }; self = .qlinkRelative(number)
        case "trackMute": guard let number else { return nil }; self = .trackMute(number)
        case "control": self = .control(tail)
        case "transport": guard let t = Transport(rawValue: tail) else { return nil }; self = .transport(t)
        case "trackVolume": guard let number else { return nil }; self = .trackVolume(number)
        case "trackPan": guard let number else { return nil }; self = .trackPan(number)
        case "trackSolo": guard let number else { return nil }; self = .trackSolo(number)
        case "trackRecArm": guard let number else { return nil }; self = .trackRecArm(number)
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let action = ControllerAction(key: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown action \(text)"))
        }
        self = action
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }
}

// MARK: - LED feedback

/// An MPC state a light on the controller can follow.
nonisolated enum LEDState: Hashable, Sendable {
    case playing, recording, overdubbing, loop, metronome, quantise
    case trackMute(Int), trackSolo(Int), trackRecArm(Int)   // 1…128

    var title: String {
        switch self {
        case .playing: "Playing"
        case .recording: "Recording"
        case .overdubbing: "Overdubbing"
        case .loop: "Loop on"
        case .metronome: "Metronome on"
        case .quantise: "Quantise on"
        case .trackMute(let n): "Track \(n) muted"
        case .trackSolo(let n): "Track \(n) solo"
        case .trackRecArm(let n): "Track \(n) rec armed"
        }
    }

    var isInRange: Bool {
        switch self {
        case .trackMute(let n), .trackSolo(let n), .trackRecArm(let n): (1...128).contains(n)
        default: true
        }
    }

    /// The property to listen to (all from the API reference).
    var property: String {
        switch self {
        case .playing: "mpc.sequencer.Playing"
        case .recording: "mpc.sequencer.RecordState"
        case .overdubbing: "mpc.sequencer.OverdubState"
        case .loop: "mpc.sequencer.Loop"
        case .metronome: "mpc.sequencer.MetronomeEnabled"
        case .quantise: "mpc.sequencer.quantiser.Enabled"
        case .trackMute(let n): "mpc.tracks.normalTracks[\(n - 1)].Mute"
        case .trackSolo(let n): "mpc.tracks.normalTracks[\(n - 1)].Solo"
        case .trackRecArm(let n): "mpc.tracks.normalTracks[\(n - 1)].RecArm"
        }
    }

    /// Lua test turning the property value into "light on". Record and overdub are 0/1/2.
    var onTest: String {
        switch self {
        case .recording, .overdubbing: "value ~= 0"
        default: "value"
        }
    }

    /// Name used in the generated Lua functions.
    var luaName: String {
        switch self {
        case .playing: "Playing"
        case .recording: "Recording"
        case .overdubbing: "Overdubbing"
        case .loop: "Loop"
        case .metronome: "Metronome"
        case .quantise: "Quantise"
        case .trackMute(let n): "Track\(n)Mute"
        case .trackSolo(let n): "Track\(n)Solo"
        case .trackRecArm(let n): "Track\(n)RecArm"
        }
    }
}

extension LEDState: Codable {
    var key: String {
        switch self {
        case .playing: "playing"
        case .recording: "recording"
        case .overdubbing: "overdubbing"
        case .loop: "loop"
        case .metronome: "metronome"
        case .quantise: "quantise"
        case .trackMute(let n): "trackMute:\(n)"
        case .trackSolo(let n): "trackSolo:\(n)"
        case .trackRecArm(let n): "trackRecArm:\(n)"
        }
    }

    init?(key: String) {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        let number = parts.count == 2 ? Int(parts[1]) : nil
        switch (parts.first ?? "", number) {
        case ("playing", nil): self = .playing
        case ("recording", nil): self = .recording
        case ("overdubbing", nil): self = .overdubbing
        case ("loop", nil): self = .loop
        case ("metronome", nil): self = .metronome
        case ("quantise", nil): self = .quantise
        case ("trackMute", let n?): self = .trackMute(n)
        case ("trackSolo", let n?): self = .trackSolo(n)
        case ("trackRecArm", let n?): self = .trackRecArm(n)
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let state = LEDState(key: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown LED state \(text)"))
        }
        self = state
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }
}

// MARK: - Rows of the mapping table

nonisolated struct ControlBinding: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    /// The name printed on the device ("Fader 3", "Play"). Becomes the Lua constant name.
    var label: String
    var trigger: MIDITrigger
    var action: ControllerAction
}

nonisolated struct LEDRule: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var label: String
    var state: LEDState
    /// The message the controller expects to light the LED.
    var light: MIDITrigger
    /// 0-based position of the `output=` line the message goes to.
    var outputIndex = 0
    /// Velocity or CC value for lit and dark. Many devices use these as colours.
    var onValue = 127
    var offValue = 0
}

// MARK: - Ports

/// One MIDI port as the `.ini` wants it: every name the port can have, macOS first, then Windows.
nonisolated struct ControllerPort: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var names: [String]

    init(names: [String]) { self.names = names }
    init(_ names: String...) { self.names = names }
}

// MARK: - Project

nonisolated struct ControllerProject: Codable, Equatable, Sendable {
    var version = 1
    /// Free text shown by the MPC.
    var device = "My Controller"
    var manufacturer = ""
    /// Base name of both files and the Lua device table: `myController` → myController.ini / .lua.
    var scriptName = "myController"
    var inputs: [ControllerPort] = []
    var outputs: [ControllerPort] = []
    var bindings: [ControlBinding] = []
    var leds: [LEDRule] = []
    /// How far each step of an endless encoder moves a Q-Link (MPC default 1.0). Applies to every endless Q-Link of this device.
    var endlessMagnitude = 1.0
    /// Whether endless encoders move Q-Links in fine steps (MPC default off).
    var qlinkFineAdjust = false

    /// A camel-case file and table name from a device name: "Xone:K3" → "xoneK3".
    static func scriptName(for device: String) -> String {
        let words = device.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
        guard let first = words.first else { return "controller" }
        var name = first.prefix(1).lowercased() + first.dropFirst()
        for word in words.dropFirst() { name += word.prefix(1).uppercased() + word.dropFirst() }
        if let c = name.first, c.isNumber { name = "device" + name }
        return name
    }
}

nonisolated extension ControllerProject {
    /// Files saved before a field existed still open: missing fields take their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? version
        device = try c.decodeIfPresent(String.self, forKey: .device) ?? device
        manufacturer = try c.decodeIfPresent(String.self, forKey: .manufacturer) ?? manufacturer
        scriptName = try c.decodeIfPresent(String.self, forKey: .scriptName) ?? scriptName
        inputs = try c.decodeIfPresent([ControllerPort].self, forKey: .inputs) ?? []
        outputs = try c.decodeIfPresent([ControllerPort].self, forKey: .outputs) ?? []
        bindings = try c.decodeIfPresent([ControlBinding].self, forKey: .bindings) ?? []
        leds = try c.decodeIfPresent([LEDRule].self, forKey: .leds) ?? []
        endlessMagnitude = try c.decodeIfPresent(Double.self, forKey: .endlessMagnitude) ?? 1.0
        qlinkFineAdjust = try c.decodeIfPresent(Bool.self, forKey: .qlinkFineAdjust) ?? false
    }

    /// Q-Link number (1…16) → the controls that drive it: knobs, endless encoders and named "Q-Link n" buttons.
    var qlinkOwners: [Int: [ControlBinding]] {
        var owners: [Int: [ControlBinding]] = [:]
        for row in bindings {
            switch row.action {
            case .qlinkAbsolute(let n), .qlinkRelative(let n): owners[n, default: []].append(row)
            case .control(let name):
                if name.hasPrefix("Q-Link "), let n = Int(name.dropFirst(7)) { owners[n, default: []].append(row) }
            default: break
            }
        }
        return owners
    }
}
