//
//  MIDIMessage.swift
//  MPC UI Studio
//
//  What a controller sends, decoded from CoreMIDI's universal packets, and a
//  guess whether a CC comes from a plain knob or an endless encoder. No
//  CoreMIDI types here, so all of it is testable without hardware.
//

import Foundation

nonisolated struct MIDIMessage: Hashable, Sendable {
    enum Kind: String, Sendable { case noteOn, noteOff, cc, pitchBend, other }

    var kind: Kind
    /// 1…16, as printed on devices.
    var channel: Int
    /// Note or CC number (0 for pitch bend).
    var number: Int
    /// Velocity, CC value, or the top 7 bits of a pitch-bend value.
    var value: Int

    /// The note or CC this message belongs to, or nil for what the MPC scripting API can't map.
    var trigger: MIDITrigger? {
        switch kind {
        case .noteOn, .noteOff: MIDITrigger(kind: .note, channel: channel, number: number)
        case .cc: MIDITrigger(kind: .cc, channel: channel, number: number)
        case .pitchBend, .other: nil
        }
    }

    var summary: String {
        switch kind {
        case .noteOn: "Note on \(number) · vel \(value) · ch \(channel)"
        case .noteOff: "Note off \(number) · ch \(channel)"
        case .cc: "CC \(number) = \(value) · ch \(channel)"
        case .pitchBend: "Pitch bend · ch \(channel)"
        case .other: "Other message"
        }
    }

    /// Decodes one 32-bit universal MIDI packet word that carries a MIDI 1.0 channel-voice message.
    /// A note-on with velocity 0 is a note-off, as the MPC treats it.
    static func parse(word: UInt32) -> MIDIMessage? {
        guard (word >> 28) & 0xF == 0x2 else { return nil }        // message type 2: MIDI 1.0 channel voice
        let status = Int((word >> 16) & 0xFF)
        let channel = (status & 0x0F) + 1
        let d1 = Int((word >> 8) & 0x7F), d2 = Int(word & 0x7F)
        switch status >> 4 {
        case 0x8: return MIDIMessage(kind: .noteOff, channel: channel, number: d1, value: d2)
        case 0x9: return MIDIMessage(kind: d2 == 0 ? .noteOff : .noteOn, channel: channel, number: d1, value: d2)
        case 0xB: return MIDIMessage(kind: .cc, channel: channel, number: d1, value: d2)
        case 0xE: return MIDIMessage(kind: .pitchBend, channel: channel, number: 0, value: d2)
        default: return MIDIMessage(kind: .other, channel: channel, number: d1, value: d2)
        }
    }

    /// The word for a message to send (channel-voice, MIDI 1.0 in a universal packet).
    static func word(kind: MIDITrigger.Kind, channel: Int, number: Int, value: Int) -> UInt32 {
        let status: UInt32 = (kind == .note ? 0x90 : 0xB0) | UInt32(max(0, min(15, channel - 1)))
        return 0x2000_0000 | (status << 16) | (UInt32(max(0, min(127, number))) << 8) | UInt32(max(0, min(127, value)))
    }
}

// MARK: - Encoder guess

/// What kind of CC a control seems to send, judged from the values seen while it was moved.
nonisolated enum EncoderGuess: Equatable, Sendable {
    case undetermined
    /// Values sweep across the range: a knob or fader. Maps to an absolute Q-Link.
    case absolute
    /// Small steps, 1…8 clockwise and 127…120 anti-clockwise: what the MPC reads as an "infinite" CC.
    case endlessTwosComplement
    /// Steps around 64 (65 up, 63 down). The MPC can't read these; the device usually has a mode switch.
    case endlessOffset

    static func guess(_ values: [Int]) -> EncoderGuess {
        guard values.count >= 3 else { return .undetermined }
        let small = values.allSatisfy { (1...8).contains($0) || (120...127).contains($0) }
        if small {
            // Climbing 1, 2, 3… from the bottom is a knob; repeated or falling small steps are an encoder.
            let climbing = zip(values, values.dropFirst()).allSatisfy { $0 < $1 } && values.allSatisfy { $0 <= 8 }
            return climbing ? .undetermined : .endlessTwosComplement
        }
        if values.allSatisfy({ (56...72).contains($0) }), values.contains(where: { $0 != 64 }) { return .endlessOffset }
        if let low = values.min(), let high = values.max(), high - low >= 12 { return .absolute }
        return .undetermined
    }

    var description: String {
        switch self {
        case .undetermined: "Move it a little more to tell what it is."
        case .absolute: "A knob or fader: values sweep from 0 to 127."
        case .endlessTwosComplement: "An endless encoder: small steps, 1–8 up and 127–120 down."
        case .endlessOffset: "An endless encoder around 64. The MPC can't read that; set the device to relative / two's complement if it has the option."
        }
    }
}
