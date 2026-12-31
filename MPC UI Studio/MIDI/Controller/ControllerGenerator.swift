//
//  ControllerGenerator.swift
//  MPC UI Studio
//
//  Turns a ControllerProject into `<name>.ini` + `<name>.lua`, following the
//  structure the MPC SDK requires (guide: "Recommended script structure"):
//  header → CONSTANTS → SHARED VARIABLES → FUNCTIONS → the seven required
//  callbacks, with OnUnload as the exact reverse of OnLoad.
//
//  Deterministic: same project, same text. Rows that can't be written are
//  reported as issues and left out, so the output is always loadable.
//

import Foundation

nonisolated struct ControllerIssue: Identifiable, Hashable, Sendable {
    enum Severity: String, Sendable { case error, warning }

    let id = UUID()
    var severity: Severity
    var message: String
    /// The binding or LED rule the issue belongs to, if any.
    var subject: UUID?
}

nonisolated struct GeneratedController: Sendable {
    var scriptName: String
    var ini: String
    var lua: String
    var issues: [ControllerIssue]

    var iniFileName: String { scriptName + ".ini" }
    var luaFileName: String { scriptName + ".lua" }
    var hasErrors: Bool { issues.contains { $0.severity == .error } }
}

nonisolated enum ControllerGenerator {

    /// Names a script must not take: globals of the script environment and Lua keywords
    /// (mirrors check_controller_script.py).
    static let reservedNames: Set<String> = [
        "mpc", "console", "JSON", "string", "table", "math", "package", "debug", "GetScript",
        "default_error_handler", "_G",
        "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if", "in",
        "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while",
    ]

    static let maxPorts = 8

    // MARK: Validation

    static func validate(_ project: ControllerProject) -> [ControllerIssue] {
        var issues: [ControllerIssue] = []
        func add(_ severity: ControllerIssue.Severity, _ message: String, _ subject: UUID? = nil) {
            issues.append(ControllerIssue(severity: severity, message: message, subject: subject))
        }

        // Identity
        let name = project.scriptName
        if !isValidScriptName(name) {
            add(.error, "The script name “\(name)” must start with a lower-case letter and use only letters, digits and underscores, and not be an MPC global.")
        }
        if oneLine(project.device).isEmpty { add(.error, "The device name is empty; the MPC ignores an .ini without it.") }
        if oneLine(project.manufacturer).isEmpty { add(.warning, "The manufacturer is not set; the SDK checker warns about it.") }

        // Ports
        for (label, ports) in [("input", project.inputs), ("output", project.outputs)] {
            if ports.count > maxPorts { add(.error, "At most \(maxPorts) \(label) ports are supported (there are \(ports.count)).") }
            for (index, port) in ports.enumerated() {
                let names = cleanNames(port.names)
                if names.isEmpty { add(.error, "\(label.capitalized) port \(index + 1) has no name.") }
                if port.names.contains(where: { $0.contains(",") }) {
                    add(.error, "\(label.capitalized) port \(index + 1): a port name can't contain a comma.")
                }
            }
        }
        if project.inputs.isEmpty || project.outputs.isEmpty {
            add(.warning, "Without both an input and an output port the MPC has nothing to match the device by.")
        }

        if !(0.05...20).contains(project.endlessMagnitude) {
            add(.error, "The endless encoder step size must be between 0.05 and 20 (the MPC default is 1).")
        }

        // Control rows
        var seen: [MIDITrigger: String] = [:]
        for row in project.bindings {
            func err(_ message: String) { add(.error, "\(row.label): \(message)", row.id) }
            if !row.action.isInRange { err("“\(row.action.title)” is out of range.") }
            if !row.trigger.isValid { err("channel must be 1–16 and the number 0–127.") }
            if !row.action.allowedKinds.contains(row.trigger.kind) {
                let wanted = row.action.allowedKinds.map(\.title).joined(separator: " or ")
                err("\(row.action.title) needs a \(wanted), not a \(row.trigger.kind.title).")
            }
            if row.trigger.isValid {
                if let first = seen[row.trigger] { err("\(row.trigger.summary) is already used by “\(first)”.") }
                else { seen[row.trigger] = row.label }
            }
        }

        // LED rows
        for rule in project.leds {
            func err(_ message: String) { add(.error, "\(rule.label): \(message)", rule.id) }
            if !rule.state.isInRange { err("“\(rule.state.title)” is out of range.") }
            if !rule.light.isValid { err("channel must be 1–16 and the number 0–127.") }
            if !(0...127).contains(rule.onValue) || !(0...127).contains(rule.offValue) { err("lit and dark values must be 0–127.") }
            if !project.outputs.indices.contains(rule.outputIndex) { err("output port \(rule.outputIndex + 1) doesn't exist.") }
        }
        return issues
    }

    static func isValidScriptName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first.isASCII, first.properties.isLowercase else { return false }
        let allowed = name.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "_") }
        return allowed && !reservedNames.contains(name)
    }

    // MARK: Generation

    static func generate(_ project: ControllerProject) -> GeneratedController {
        let issues = validate(project)
        let bad = Set(issues.filter { $0.severity == .error }.compactMap(\.subject))
        let rows = project.bindings.filter { !bad.contains($0.id) }
        let lights = project.leds.filter { !bad.contains($0.id) }
        let name = project.scriptName

        let ini = makeINI(project)
        let lua = LuaWriter(project: project, name: name, rows: rows, lights: lights).text()
        return GeneratedController(scriptName: name, ini: ini, lua: lua, issues: issues)
    }

    // MARK: .ini

    private static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Names trimmed (spaces around a comma would become part of the name) and without commas or blanks.
    private static func cleanNames(_ names: [String]) -> [String] {
        names.map { oneLine($0) }.filter { !$0.isEmpty && !$0.contains(",") }
    }

    private static func makeINI(_ project: ControllerProject) -> String {
        var lines = [
            "[info]",
            "; MPC controller script definition. Comments must be on their own line.",
            "device=\(oneLine(project.device))",
        ]
        let maker = oneLine(project.manufacturer)
        if !maker.isEmpty { lines.append("manufacturer=\(maker)") }
        lines.append("; One line per port. Each line lists every name the port may have (macOS first, then Windows),")
        lines.append("; separated by commas with no spaces around them. The order of the output lines is the port index")
        lines.append("; used by midiOut.Send...() in the script.")
        for port in project.inputs.prefix(maxPorts) {
            let names = cleanNames(port.names)
            if !names.isEmpty { lines.append("input=" + names.joined(separator: ",")) }
        }
        for port in project.outputs.prefix(maxPorts) {
            let names = cleanNames(port.names)
            if !names.isEmpty { lines.append("output=" + names.joined(separator: ",")) }
        }
        lines.append("; Must be a .lua file in the same directory as this .ini file.")
        lines.append("script=\(project.scriptName).lua")
        lines.append("; Scripting interface version this script was written against (major.minor).")
        lines.append("scriptVersion=1.0")
        return lines.joined(separator: "\n") + "\n"
    }
}

// MARK: - Lua

private nonisolated struct LuaWriter {
    let project: ControllerProject
    let name: String
    let rows: [ControlBinding]
    let lights: [LEDRule]

    /// Constant names, made unique across the whole script.
    private var constants: [UUID: String] = [:]
    private var lightConstants: [UUID: String] = [:]

    init(project: ControllerProject, name: String, rows: [ControlBinding], lights: [LEDRule]) {
        self.project = project
        self.name = name
        self.rows = rows
        self.lights = lights

        var used: Set<String> = ["deviceName"]
        func unique(_ base: String) -> String {
            var candidate = base, n = 2
            while used.contains(candidate) || ControllerGenerator.reservedNames.contains(candidate) {
                candidate = base + String(n); n += 1
            }
            used.insert(candidate)
            return candidate
        }
        for row in rows {
            constants[row.id] = unique(Self.identifier(row.label, fallback: "control") + (row.trigger.kind == .note ? "Note" : "CC"))
        }
        for rule in lights {
            lightConstants[rule.id] = unique(Self.identifier(rule.label, fallback: "light") + "Light" + (rule.light.kind == .note ? "Note" : "CC"))
        }
    }

    /// camelCase ASCII identifier from a label.
    static func identifier(_ label: String, fallback: String) -> String {
        let words = label.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
        guard let first = words.first else { return fallback }
        var id = first.prefix(1).lowercased() + first.dropFirst()
        for word in words.dropFirst() { id += word.prefix(1).uppercased() + word.dropFirst() }
        if let c = id.first, c.isNumber { id = "c" + id }
        return id
    }

    private func const(_ row: ControlBinding) -> String { constants[row.id] ?? "unknown" }
    private func const(_ rule: LEDRule) -> String { lightConstants[rule.id] ?? "unknown" }
    private var scriptRows: [ControlBinding] { rows.filter { !$0.action.isDirect } }
    private var usedChannels: [Int] {
        Set(rows.map(\.trigger.channel) + lights.map(\.light.channel)).sorted()
    }
    private func channel(_ n: Int) -> String { "channel\(n)" }
    private func port(_ index: Int) -> String { "outPort\(index + 1)" }
    private var hasEndless: Bool { rows.contains { if case .qlinkRelative = $0.action { true } else { false } } }
    private var magnitudeChanged: Bool { hasEndless && project.endlessMagnitude != 1.0 }
    private var usesEndlessSettings: Bool { magnitudeChanged || (hasEndless && project.qlinkFineAdjust) }
    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.1f", value) : String(value)
    }
    private var hasTrackActions: Bool {
        rows.contains { row in
            switch row.action {
            case .trackVolume, .trackPan, .trackSolo, .trackRecArm: true
            default: false
            }
        }
    }

    // MARK: Sections

    func text() -> String {
        var out: [String] = []
        out += header()
        out += constantsSection()
        out += ["------------------------------------- SHARED VARIABLES ----------------------------------------", "",
                "-- None: every mapping and light is derived from the constants above.", ""]
        out += functionsSection()
        out += callbacksSection()
        return out.joined(separator: "\n")
    }

    private func header() -> [String] {
        let device = project.device.replacingOccurrences(of: "\n", with: " ")
        return [
            "-----------------------------------------------------------------------------------------------",
            "-- \(name).lua",
            "--",
            "-- MPC controller script for \(device), generated by Plugin Studio.",
            "-- \(rows.count) control\(rows.count == 1 ? "" : "s"), \(lights.count) light\(lights.count == 1 ? "" : "s"). Change the numbers below to match your device's MIDI implementation.",
            "-- Not yet run in MPC: check the mapping on the device.",
            "-----------------------------------------------------------------------------------------------",
            "",
        ]
    }

    private func constantsSection() -> [String] {
        var out = ["----------------------------------------- CONSTANTS -------------------------------------------", ""]
        out.append("local deviceName = \"\(name)\";     -- must match the file name; also used as the listener id")
        for (index, _) in project.outputs.enumerated() where lights.contains(where: { $0.outputIndex == index }) {
            out.append("local \(port(index)) = \(index);                -- output line \(index + 1) in the .ini (ports are zero-based)")
        }
        out.append("")
        for ch in usedChannels { out.append("local \(channel(ch)) = \(ch - 1);               -- MIDI channel \(ch) (channels are zero-based)") }
        if usesEndlessSettings {
            out.append("")
            if magnitudeChanged { out.append("local endlessMagnitude = \(Self.number(project.endlessMagnitude));   -- step size of endless encoders (MPC default 1.0)") }
            if project.qlinkFineAdjust { out.append("local qlinkFineAdjust = true;       -- endless encoders move Q-Links in fine steps (MPC default false)") }
        }
        if !rows.isEmpty { out.append("") }
        for row in rows { out.append("local \(const(row)) = \(row.trigger.number);   -- \(row.label): \(row.action.title)") }
        if !lights.isEmpty { out.append("") }
        for rule in lights {
            out.append("local \(const(rule)) = \(rule.light.number);   -- \(rule.label): lit while \(rule.state.title.lowercased())")
            out.append("local \(const(rule))On = \(rule.onValue);")
            out.append("local \(const(rule))Off = \(rule.offValue);")
        }
        out.append("")
        return out
    }

    // MARK: Functions

    /// The statement(s) a script row runs. `value` is the CC value 0…127 for continuous rows.
    private func body(_ action: ControllerAction) -> [String] {
        switch action {
        case .transport(let t): return [t.lua]
        case .trackVolume(let n): return trackLines(n) { "track.Volume.value = value / 127;" }
        case .trackPan(let n): return trackLines(n) { "track.Pan.value = value / 127;" }
        case .trackSolo(let n): return trackLines(n) { "track.Solo.value = not track.Solo.value;" }
        case .trackRecArm(let n): return trackLines(n) { "track.RecArm.value = not track.RecArm.value;" }
        default: return []
        }
    }

    private func trackLines(_ number: Int, _ statement: () -> String) -> [String] {
        ["local track = trackAt(\(number - 1));", "if track ~= nil then", "    " + statement(), "end"]
    }

    private func handler(_ row: ControlBinding) -> [String] {
        var lines = body(row.action).map { "        " + $0 }
        var signature = "function()"
        if row.action.isContinuous {
            signature = "function(value)"
        } else if row.trigger.kind == .cc {
            // A CC used as a button: act on the press, not on the release (value 0).
            signature = "function(value)"
            lines = ["        if value > 0 then"] + lines.map { "    " + $0 } + ["        end"]
        }
        return ["    [\(channel(row.trigger.channel)) * 128 + \(const(row))] = \(signature)"] + lines + ["    end,"]
    }

    private func functionsSection() -> [String] {
        var out = ["----------------------------------------- FUNCTIONS -------------------------------------------", ""]

        if hasTrackActions {
            out += [
                "local function trackAt(index)",
                "    -- Tracks come and go: never index past Count.",
                "    if index < mpc.tracks.normalTracks.Count.value then",
                "        return mpc.tracks.normalTracks[index];",
                "    end",
                "    return nil;",
                "end",
                "",
            ]
        }

        // Handlers keyed by channel * 128 + number.
        let noteRows = scriptRows.filter { $0.trigger.kind == .note }
        let ccRows = scriptRows.filter { $0.trigger.kind == .cc }
        out.append("-- Handlers keyed by channel * 128 + note.")
        out.append("local noteHandlers = {")
        out += noteRows.flatMap(handler)
        out.append("};")
        out.append("")
        out.append("-- Handlers keyed by channel * 128 + cc.")
        out.append("local ccHandlers = {")
        out += ccRows.flatMap(handler)
        out.append("};")
        out.append("")

        // One light function per MPC state.
        var order: [LEDState] = []
        for rule in lights where !order.contains(rule.state) { order.append(rule.state) }
        for state in order {
            out.append("local function update\(state.luaName)Lights(value)")
            out.append("    local on = \(state.onTest);")
            for rule in lights where rule.state == state {
                out.append("    \(send(rule, value: "on and \(const(rule))On or \(const(rule))Off"))")
            }
            out.append("end")
            out.append("")
        }
        return out
    }

    private func send(_ rule: LEDRule, value: String) -> String {
        let call = rule.light.kind == .note ? "SendMIDINoteOn" : "SendMIDICC"
        return "\(name).midiOut.\(call)(\(channel(rule.light.channel)), \(const(rule)), \(value), \(port(rule.outputIndex)));"
    }

    // MARK: Callbacks

    private func callbacksSection() -> [String] {
        var out = [
            "--------------------------- REQUIRED FUNCTIONS -------------------------",
            "---------------------------- Called from MPC ---------------------------",
            "",
            "function \(name).HandleMIDINoteOn(channel, note, velocity)",
            "    local handle = noteHandlers[channel * 128 + note];",
            "    if handle ~= nil then",
            "        handle(velocity);",
            "    end",
            "end",
            "",
            "function \(name).HandleMIDINoteOff(channel, note, velocity)",
            "end",
            "",
            "function \(name).HandleMIDICC(channel, cc, value)",
            "    local handle = ccHandlers[channel * 128 + cc];",
            "    if handle ~= nil then",
            "        handle(value);",
            "    end",
            "end",
            "",
            "function \(name).HandleMIDISysex(sysexChars)",
            "end",
            "",
            "function \(name).HandleTimer()",
            "end",
            "",
        ]

        let states = lights.reduce(into: [LEDState]()) { if !$0.contains($1.state) { $0.append($1.state) } }

        // OnLoad
        out.append("function \(name).OnLoad()")
        out.append("    -- Script state survives disconnection and reconnection; nothing is kept between loads.")
        for row in rows { out += loadLines(row).map { "    " + $0 } }
        if magnitudeChanged { out.append("    \(name).mappings.controlSurface.qlinks.SetInfiniteCCMagnitude(endlessMagnitude);") }
        if hasEndless && project.qlinkFineAdjust { out.append("    \(name).mappings.controlSurface.qlinks.SetQLinkFineAdjust(qlinkFineAdjust);") }
        if !states.isEmpty { out.append("") ; out.append("    -- Follow MPC state. Listeners are not called on registration, so sync the lights by hand.") }
        for state in states { out.append("    \(state.property):listen(update\(state.luaName)Lights, deviceName);") }
        if !states.isEmpty { out.append("") }
        for state in states { out.append("    update\(state.luaName)Lights(\(state.property).value);") }
        out.append("end")
        out.append("")

        // OnUnload: the reverse
        out.append("function \(name).OnUnload()")
        out.append("    -- Undo everything OnLoad did.")
        for state in states.reversed() { out.append("    \(state.property):stopListening(deviceName);") }
        if !lights.isEmpty { out.append("") }
        for rule in lights.reversed() { out.append("    \(send(rule, value: "\(const(rule))Off"))") }
        if usesEndlessSettings { out.append("") }
        if hasEndless && project.qlinkFineAdjust { out.append("    \(name).mappings.controlSurface.qlinks.SetQLinkFineAdjust(false);") }
        if magnitudeChanged { out.append("    \(name).mappings.controlSurface.qlinks.SetInfiniteCCMagnitude(1.0);") }
        if !rows.isEmpty { out.append("") }
        for row in rows.reversed() { out += unloadLines(row).map { "    " + $0 } }
        out.append("end")
        return out
    }

    private func loadLines(_ row: ControlBinding) -> [String] {
        let ch = channel(row.trigger.channel), n = const(row)
        let map = "\(name).mappings"
        switch row.action {
        case .mpcPad(let p): return ["\(map).pads.AddNoteToMpcPad(\(ch), \(n), \(p - 1));"]
        case .qlinkAbsolute(let q): return ["\(map).controlSurface.qlinks.AddAbsoluteCCToQLink(\(ch), \(n), \(q - 1));"]
        case .qlinkRelative(let q): return ["\(map).controlSurface.qlinks.AddInfiniteCCToQLink(\(ch), \(n), \(q - 1));"]
        case .trackMute(let t): return ["\(map).tracks.mutes.AddNoteToTrackMute(\(ch), \(n), \(t - 1));"]
        case .control(let c):
            let call = row.trigger.kind == .note ? "AddNoteToControl" : "AddCCToControl"
            return ["\(map).controlSurface.\(call)(\(ch), \(n), \"\(c)\");"]
        default:
            let call = row.trigger.kind == .note ? "AddNoteToScript" : "AddCCToScript"
            return ["\(map).script.\(call)(\(ch), \(n));"]
        }
    }

    private func unloadLines(_ row: ControlBinding) -> [String] {
        let ch = channel(row.trigger.channel), n = const(row)
        let map = "\(name).mappings"
        switch row.action {
        case .mpcPad: return ["\(map).pads.RemoveNoteToMpcPad(\(ch), \(n));"]
        case .qlinkAbsolute: return ["\(map).controlSurface.qlinks.RemoveAbsoluteCCToQLink(\(ch), \(n));"]
        case .qlinkRelative: return ["\(map).controlSurface.qlinks.RemoveInfiniteCCToQLink(\(ch), \(n));"]
        case .trackMute: return ["\(map).tracks.mutes.RemoveNoteToTrackMute(\(ch), \(n));"]
        case .control:
            let call = row.trigger.kind == .note ? "RemoveNoteToControl" : "RemoveCCToControl"
            return ["\(map).controlSurface.\(call)(\(ch), \(n));"]
        default:
            let call = row.trigger.kind == .note ? "RemoveNoteToScript" : "RemoveCCToScript"
            return ["\(map).script.\(call)(\(ch), \(n));"]
        }
    }
}
