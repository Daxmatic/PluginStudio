//
//  ControllerEditor.swift
//  MPC UI Studio
//
//  State of the MIDI screen: the controller project being edited, where it is
//  saved, the SDK check, and installing on this Mac (only when asked).
//

import Foundation
import Observation

@MainActor
@Observable
final class ControllerEditor {

    /// Folder that holds all controller projects. Set from the plugin projects folder.
    var root: URL

    var project = ControllerProject() {
        didSet {
            guard project != oldValue else { return }
            isDirty = true
            check = nil
        }
    }
    /// Where the open project is saved; nil until the first save.
    private(set) var folder: URL?
    private(set) var isDirty = false
    private(set) var isOpen = false

    private(set) var check: ControllerCheckResult?
    private(set) var isChecking = false
    var statusMessage: String?
    var errorMessage: String?

    /// The manufacturer from Setup, used for new projects.
    var defaultManufacturer = ""

    /// CoreMIDI: connected devices, live messages, LED test sends. Started when the MIDI screen opens.
    let midi = MIDIService()

    func startMIDI() {
        midi.onMessage = { [weak self] message, _ in self?.receive(message) }
        midi.start()
    }

    init(root: URL = FileManager.default.temporaryDirectory.appendingPathComponent("mpc-controllers")) {
        self.root = root
    }

    private var store: ControllerStore { ControllerStore(root: root) }

    /// Output for the current state. Cheap, so computed on demand instead of cached.
    var generated: GeneratedController { ControllerGenerator.generate(project) }
    var issues: [ControllerIssue] { ControllerGenerator.validate(project) }

    func issues(for id: UUID) -> [ControllerIssue] { issues.filter { $0.subject == id } }
    var generalIssues: [ControllerIssue] { issues.filter { $0.subject == nil } }

    /// Controller folders saved so far.
    var saved: [URL] { store.list() }

    // MARK: Project lifecycle

    func newProject() {
        project = ControllerProject()
        project.manufacturer = defaultManufacturer
        folder = nil
        isOpen = true
        isDirty = true
        check = nil
        statusMessage = nil
    }

    func open(_ folder: URL) {
        do {
            project = try store.load(folder)
            self.folder = folder
            isOpen = true
            isDirty = false
            check = nil
            statusMessage = "Opened \(project.device)"
        } catch {
            errorMessage = "Could not open \(folder.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func close() {
        isOpen = false
        folder = nil
        isDirty = false
        check = nil
    }

    func save() throws {
        let result = try store.save(project)
        folder = result.folder
        isDirty = false
        statusMessage = result.wroteScript
            ? "Saved \(project.scriptName).ini and \(project.scriptName).lua"
            : "Saved the project, but not the .ini and .lua: fix the errors first."
    }

    // MARK: Choosing the controller

    /// Picks the controller to map. The device name and the ports come from what is connected, because they
    /// have to match exactly for the MPC to load the script; the script name follows the device name.
    func selectController(_ device: String?, fillProject: Bool = true) {
        midi.selectDevice(device)
        guard fillProject, let device else { return }
        setDevice(device)
        if project.manufacturer.trimmingCharacters(in: .whitespaces).isEmpty { project.manufacturer = defaultManufacturer }
        // All ports to start with; the Output tab switches the ones the script doesn't need off.
        let all = midi.controllerPorts(of: device)
        project.inputs = all.filter { $0.input != nil }.map { ControllerPort(names: $0.names) }
        project.outputs = all.filter { $0.output != nil }.map { ControllerPort(names: $0.names) }
        statusMessage = all.count > 1
            ? "Using \(device), which has \(all.count) ports. On the Output tab, switch off the ports the script doesn't need and add the Windows names."
            : "Using \(device). Add the Windows port names on the Output tab if you use it there."
    }

    // MARK: Ports of the controller

    /// Whether the project lists this port. Matched by its first name, so adding Windows names to a line keeps it matched.
    func usesPort(_ port: MIDIControllerPort) -> Bool {
        guard let first = port.names.first else { return false }
        return (project.inputs + project.outputs).contains { $0.names.first?.trimmingCharacters(in: .whitespaces) == first }
    }

    /// Switches one port of the controller on or off. The other lines, including names you added, stay as they are,
    /// and the lines keep the controller's own order because that order is the port index used for lights.
    func setPort(_ port: MIDIControllerPort, used: Bool) {
        guard let device = midi.selectedDevice else { return }
        let all = midi.controllerPorts(of: device)
        let keep = all.filter { $0.id == port.id ? used : usesPort($0) }
        let known = Set(all.compactMap { $0.names.first })

        func lines(_ existing: [ControllerPort], has direction: (MIDIControllerPort) -> Bool) -> [ControllerPort] {
            let ours = keep.filter(direction).map { wanted in
                existing.first { $0.names.first?.trimmingCharacters(in: .whitespaces) == wanted.names.first } ?? ControllerPort(names: wanted.names)
            }
            let others = existing.filter { line in !known.contains(line.names.first?.trimmingCharacters(in: .whitespaces) ?? "") }
            return ours + others
        }
        project.inputs = lines(project.inputs) { $0.input != nil }
        project.outputs = lines(project.outputs) { $0.output != nil }
    }

    /// A project opened later finds its controller again when it is plugged in, without touching the project.
    func syncSelectionWithProject() {
        guard midi.selectedDevice == nil, midi.devices.contains(project.device) else { return }
        selectController(project.device, fillProject: false)
    }

    // MARK: Slots (what the map screen shows)

    /// The control mapped to a slot, if any. Q-Link knobs and endless encoders share a slot.
    func binding(for slot: ControllerAction) -> ControlBinding? {
        project.bindings.first { $0.action.slot == slot.slot }
    }

    /// Maps a slot by hand, with a placeholder message to edit.
    func mapManually(_ slot: ControllerAction) {
        guard binding(for: slot) == nil else { return }
        let used = Set(project.bindings.map(\.trigger))
        let kind = slot.allowedKinds.first ?? .note
        var number = 0
        while used.contains(MIDITrigger(kind: kind, number: number)), number < 127 { number += 1 }
        project.bindings.append(ControlBinding(label: slot.title, trigger: MIDITrigger(kind: kind, number: number), action: slot))
    }

    func unmap(_ slot: ControllerAction) {
        project.bindings.removeAll { $0.action.slot == slot.slot }
        if isLearning(slot) { stopLearning() }
    }

    /// Whether this slot is the one waiting for a control (also while a CC is still being sampled).
    func isLearning(_ slot: ControllerAction) -> Bool {
        switch learning {
        case .slot(let action): return action.slot == slot.slot
        case .control(let id): return binding(for: slot)?.id == id
        default: return false
        }
    }

    // MARK: Editing helpers

    /// Changing the device name also renames the script, as long as the name was still the automatic one.
    func setDevice(_ name: String) {
        let followed = project.scriptName == ControllerProject.scriptName(for: project.device)
        project.device = name
        if followed { project.scriptName = ControllerProject.scriptName(for: name) }
    }

    func addBinding() {
        let next = (project.bindings.last?.trigger.number ?? -1) + 1
        project.bindings.append(ControlBinding(
            label: "Control \(project.bindings.count + 1)",
            trigger: MIDITrigger(kind: .note, number: min(next, 127)),
            action: .transport(.play)))
    }

    func addLED() {
        project.leds.append(LEDRule(
            label: "Light \(project.leds.count + 1)", state: .playing,
            light: MIDITrigger(kind: .note, number: 0)))
    }

    func removeBinding(_ id: UUID) { project.bindings.removeAll { $0.id == id } }
    func removeLED(_ id: UUID) { project.leds.removeAll { $0.id == id } }

    func addPort(input: Bool) {
        if input { project.inputs.append(ControllerPort(names: [""])) }
        else { project.outputs.append(ControllerPort(names: [""])) }
    }

    func removePort(_ id: UUID, input: Bool) {
        if input { project.inputs.removeAll { $0.id == id } } else { project.outputs.removeAll { $0.id == id } }
    }

    /// Switches a row to another action category and moves its message type if the old one doesn't fit.
    func setCategory(_ category: ActionCategory, for id: UUID) {
        guard let i = project.bindings.firstIndex(where: { $0.id == id }) else { return }
        let action = ControllerAction.make(category, keeping: project.bindings[i].action)
        project.bindings[i].action = action
        if !action.allowedKinds.contains(project.bindings[i].trigger.kind), let kind = action.allowedKinds.first {
            project.bindings[i].trigger.kind = kind
        }
    }

    // MARK: MIDI learn

    enum LearnTarget: Equatable {
        /// Fills the note or CC a control sends.
        case control(UUID)
        /// Fills the message that lights an LED; many devices use the button's own number.
        case light(UUID)
        /// A slot of the map screen (a Q-Link, a pad, a button…): the row is created when the first message arrives.
        case slot(ControllerAction)
    }

    /// The row waiting for a control to be moved.
    private(set) var learning: LearnTarget?
    /// What the last learn found, for the row's owner to read.
    private(set) var learnNote: String?
    private var learnTrigger: MIDITrigger?
    private var learnSamples: [Int] = []
    private var learnTask: Task<Void, Never>?

    /// How long a CC keeps collecting values after the first one, so a twist shows knob or endless encoder.
    var learnWindow: Duration = .milliseconds(900)

    func startLearning(_ target: LearnTarget) {
        stopLearning()
        learning = target
        learnNote = "Press the button or move the control on the device…"
    }

    func dismissLearnNote() { if learning == nil { learnNote = nil } }

    func stopLearning() {
        learnTask?.cancel()
        learnTask = nil
        learning = nil
        learnTrigger = nil
        learnSamples = []
    }

    /// Feed every incoming message here; it only does something while a row is learning.
    func receive(_ message: MIDIMessage) {
        guard let requested = learning else { return }
        guard let trigger = message.trigger else {
            if message.kind != .noteOff { learnNote = "That message type (pitch bend, aftertouch…) can't be mapped by an MPC script; it passes through as normal MIDI." }
            return
        }
        // After the first message only the same CC counts; its values show what kind of control it is.
        if let first = learnTrigger {
            if trigger == first, trigger.kind == .cc { learnSamples.append(message.value) }
            return
        }
        if message.kind == .noteOff { return }
        learnTrigger = trigger
        let target = resolve(requested, trigger: trigger)
        learning = target
        apply(trigger, to: target)
        if trigger.kind == .note {
            finishLearning(target)
        } else {
            learnSamples = [message.value]
            learnNote = "Learned \(trigger.summary). Keep turning it a moment…"
            learnTask = Task { [weak self, learnWindow] in
                try? await Task.sleep(for: learnWindow)
                guard !Task.isCancelled else { return }
                self?.finishLearning(target)
            }
        }
    }

    /// A slot becomes a row the moment something is learned for it, so cancelling leaves no empty rows behind.
    private func resolve(_ target: LearnTarget, trigger: MIDITrigger) -> LearnTarget {
        guard case .slot(let action) = target else { return target }
        if let existing = binding(for: action) { return .control(existing.id) }
        let row = ControlBinding(label: action.title, trigger: trigger, action: action)
        project.bindings.append(row)
        return .control(row.id)
    }

    private func apply(_ trigger: MIDITrigger, to target: LearnTarget) {
        switch target {
        case .slot: break
        case .control(let id):
            guard let i = project.bindings.firstIndex(where: { $0.id == id }) else { return }
            project.bindings[i].trigger = trigger
        case .light(let id):
            guard let i = project.leds.firstIndex(where: { $0.id == id }) else { return }
            project.leds[i].light = trigger
        }
    }

    private func finishLearning(_ target: LearnTarget) {
        defer { stopLearning() }
        guard let trigger = learnTrigger else { return }
        var note = "Learned \(trigger.summary)."

        switch target {
        case .light:
            note += " Lights often use the same number as the button. If the LED stays dark, try another number."
        case .slot: break
        case .control(let id):
            guard let i = project.bindings.firstIndex(where: { $0.id == id }) else { return }
            let action = project.bindings[i].action
            if let other = project.bindings.first(where: { $0.id != id && $0.trigger == trigger }) {
                note += " It is already used by “\(other.label)”: one of the two has to change."
            }
            if !action.allowedKinds.contains(trigger.kind) {
                note += " \(action.title) needs a \(action.allowedKinds.map(\.title).joined(separator: " or ")), but this sent a \(trigger.kind.title)."
            }
            if trigger.kind == .cc {
                let guess = EncoderGuess.guess(learnSamples)
                note += " " + guess.description
                switch (guess, action.category) {
                case (.endlessTwosComplement, .qlinkKnob):
                    setCategory(.qlinkEndless, for: id)
                    note += " Changed to Q-Link (endless encoder)."
                case (.absolute, .qlinkEndless):
                    setCategory(.qlinkKnob, for: id)
                    note += " Changed to Q-Link (knob or fader)."
                case (.endlessTwosComplement, .trackVolume), (.endlessTwosComplement, .trackPan):
                    note += " A volume or pan needs absolute positions, so this control won't work for it."
                case (.endlessOffset, .qlinkKnob), (.endlessOffset, .qlinkEndless):
                    note += " It will not move the Q-Link correctly as it is."
                default: break
                }
            }
        }
        learnNote = note
    }

    // MARK: Detected ports

    /// Adds a connected CoreMIDI port to the `.ini` with every name it is known by. Skips ports already listed.
    func addDetected(_ port: MIDIPortInfo, input: Bool) {
        let names = port.candidateNames
        guard !names.isEmpty else { return }
        let existing = (input ? project.inputs : project.outputs).flatMap(\.names).map { $0.trimmingCharacters(in: .whitespaces) }
        guard !names.contains(where: existing.contains) else {
            statusMessage = "\(port.title) is already in the list."
            return
        }
        if input { project.inputs.append(ControllerPort(names: names)) } else { project.outputs.append(ControllerPort(names: names)) }
        statusMessage = "Added \(port.title). Add the Windows name by hand if you use the controller there."
    }

    // MARK: SDK check

    func runCheck(sdk: URL, python: String) async {
        let files = generated
        guard !files.hasErrors else {
            check = ControllerCheckResult(failure: "Fix the errors above first; the checker only sees what could be written.")
            return
        }
        isChecking = true
        let snapshot = project
        let result = await ControllerChecker.check(files, sdk: sdk, python: python)
        isChecking = false
        // The project may have changed while the checker ran; a result for old text would mislead.
        if snapshot == project { check = result }
    }

    // MARK: Install (only on request)

    /// Copies the pair into the desktop MPC's user Devices folder.
    func installOnThisMac(devices: URL = ControllerStore.desktopDevicesFolder) {
        let files = generated
        guard !files.hasErrors else { errorMessage = "Fix the errors before installing."; return }
        do {
            let installed = try ControllerStore.install(files, into: devices)
            statusMessage = "Installed in \(installed.path). In MPC choose Tools → Reload Controller Scripts."
        } catch {
            errorMessage = "Could not install: \(error.localizedDescription)"
        }
    }
}
