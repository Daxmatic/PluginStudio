//
//  MIDIService.swift
//  MPC UI Studio
//
//  CoreMIDI for the MIDI screen: lists what is connected, listens to every
//  input for MIDI learn and the live meters, and sends test messages so LED
//  values can be tried on the device. Needs no entitlement (the app is not
//  sandboxed), and sends nothing unless you press a test button.
//

import CoreMIDI
import Foundation
import Observation

/// One CoreMIDI endpoint (an input of the MPC's point of view is a "source").
nonisolated struct MIDIPortInfo: Identifiable, Hashable, Sendable {
    /// CoreMIDI's unique ID, stable across launches.
    var id: Int32
    var ref: MIDIEndpointRef
    var endpointName: String
    var displayName: String
    var entityName: String
    var deviceName: String
    var online: Bool
    /// CoreMIDI's unique ID of the entity (the In/Out pair) the endpoint belongs to; 0 when it has none.
    var entityID: Int32 = 0

    /// Every name this port may be known by, without duplicates or blanks. The `.ini` wants all names a
    /// port can have, so the list can go into one `input=`/`output=` line as it is.
    var candidateNames: [String] {
        var seen = Set<String>()
        return [endpointName, entityName, deviceName, displayName]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains(",") && seen.insert($0).inserted }
    }

    var title: String { displayName.isEmpty ? endpointName : displayName }

    /// The device this port belongs to, as one name for the picker and for `device=` in the .ini.
    var deviceKey: String {
        for name in [deviceName, endpointName, displayName] where !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        return "MIDI device"
    }
}

/// One port of a controller as the MPC sees it: the input and the output that belong together (for example
/// "DAW" or "MIDI"). A controller can have several. Both directions list the same names, as official scripts do.
nonisolated struct MIDIControllerPort: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    /// Device to MPC (a CoreMIDI source), if this port has one.
    var input: MIDIPortInfo?
    /// MPC to device (a CoreMIDI destination), if this port has one.
    var output: MIDIPortInfo?

    /// Every name either direction goes by, without duplicates.
    var names: [String] {
        var seen = Set<String>()
        return ((output?.candidateNames ?? []) + (input?.candidateNames ?? [])).filter { seen.insert($0).inserted }
    }
}

@MainActor
@Observable
final class MIDIService {

    struct Entry: Identifiable, Sendable {
        let id: Int
        let message: MIDIMessage
        let source: String
        let time: Date
    }

    struct Latest: Sendable {
        var value: Int
        var time: Date
    }

    /// Set by `refresh()`; settable so tests can stand in for hardware.
    var sources: [MIDIPortInfo] = []
    var destinations: [MIDIPortInfo] = []
    private(set) var recent: [Entry] = []
    /// The newest value of every note or CC seen, for the live meters in the rows.
    private(set) var latest: [MIDITrigger: Latest] = [:]
    private(set) var error: String?
    private(set) var isRunning = false

    /// The controller being mapped (a `MIDIPortInfo.deviceKey`). nil listens to every input.
    private(set) var selectedDevice: String?
    /// Where LED test messages go: an output of the selected device.
    private(set) var destinationID: Int32?

    /// Called for every message that passes the source filter (MIDI learn hooks in here).
    var onMessage: ((MIDIMessage, MIDIPortInfo?) -> Void)?

    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()
    private var connected: Set<Int32> = []
    private var counter = 0

    // MARK: Start

    func start() {
        guard !isRunning else { return }
        var status = MIDIClientCreateWithBlock("Plugin Studio" as CFString, &client) { [weak self] notification in
            // Read what we need here: the pointer is only valid during the callback.
            guard notification.pointee.messageID == .msgSetupChanged else { return }
            Task { @MainActor in self?.refresh() }
        }
        guard status == noErr else { error = "Could not start CoreMIDI (error \(status))."; return }

        status = MIDIInputPortCreateWithProtocol(client, "Plugin Studio In" as CFString, ._1_0, &inPort) { [weak self] list, refCon in
            var messages: [MIDIMessage] = []
            for packet in list.unsafeSequence() {
                // `words` is a fixed 64-word tuple; only the first `wordCount` are valid.
                let count = Int(packet.pointee.wordCount)
                withUnsafeBytes(of: packet.pointee.words) { raw in
                    let words = raw.bindMemory(to: UInt32.self)
                    for index in 0..<min(count, words.count) {
                        if let message = MIDIMessage.parse(word: words[index]) { messages.append(message) }
                    }
                }
            }
            guard !messages.isEmpty else { return }
            let source = Int32(truncatingIfNeeded: Int(bitPattern: refCon))
            Task { @MainActor in self?.receive(messages, from: source) }
        }
        guard status == noErr else { error = "Could not open a MIDI input (error \(status))."; return }

        status = MIDIOutputPortCreate(client, "Plugin Studio Out" as CFString, &outPort)
        if status != noErr { error = "Could not open a MIDI output (error \(status))." }

        isRunning = true
        refresh()
    }

    /// Re-reads the connected devices and listens to new inputs.
    func refresh() {
        sources = (0..<MIDIGetNumberOfSources()).compactMap { Self.info(MIDIGetSource($0)) }
        destinations = (0..<MIDIGetNumberOfDestinations()).compactMap { Self.info(MIDIGetDestination($0)) }

        for source in sources where source.online && !connected.contains(source.id) {
            let refCon = UnsafeMutableRawPointer(bitPattern: Int(source.id))
            if MIDIPortConnectSource(inPort, source.ref, refCon) == noErr { connected.insert(source.id) }
        }
        connected = connected.filter { id in sources.contains { $0.id == id } }
        updateDestination()
    }

    // MARK: Choosing a controller

    /// Connected controllers by name, from inputs and outputs together.
    var devices: [String] {
        Set((sources + destinations).filter(\.online).map(\.deviceKey))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The selected controller is plugged in right now.
    var isConnected: Bool {
        guard let device = selectedDevice else { return false }
        return (sources + destinations).contains { $0.online && $0.deviceKey == device }
    }

    /// Inputs and outputs of one controller.
    func ports(of device: String) -> (inputs: [MIDIPortInfo], outputs: [MIDIPortInfo]) {
        (sources.filter { $0.deviceKey == device }, destinations.filter { $0.deviceKey == device })
    }

    /// The ports of one controller, each with its input and output joined by the entity they belong to.
    func controllerPorts(of device: String) -> [MIDIControllerPort] {
        let found = ports(of: device)
        var order: [String] = []
        var byKey: [String: MIDIControllerPort] = [:]

        func add(_ info: MIDIPortInfo, isInput: Bool) {
            let key = info.entityID != 0 ? "entity-\(info.entityID)" : "endpoint-\(info.id)"
            if byKey[key] == nil {
                order.append(key)
                let title = info.entityName.isEmpty ? info.title : info.entityName
                byKey[key] = MIDIControllerPort(id: key, title: title)
            }
            if isInput { byKey[key]?.input = info } else { byKey[key]?.output = info }
        }
        found.inputs.forEach { add($0, isInput: true) }
        found.outputs.forEach { add($0, isInput: false) }
        return order.compactMap { byKey[$0] }
    }

    /// Listen to one controller (and send tests to it), or to everything with nil.
    func selectDevice(_ device: String?) {
        selectedDevice = device
        updateDestination()
    }

    /// Tests only ever go to the selected controller, never to some other device that happens to be connected.
    private func updateDestination() {
        guard let device = selectedDevice else { destinationID = nil; return }
        let own = destinations.filter { $0.online && $0.deviceKey == device }
        if let id = destinationID, own.contains(where: { $0.id == id }) { return }
        destinationID = own.first?.id
    }

    func selectDestination(_ id: Int32?) { destinationID = id }

    // MARK: Receive

    private func receive(_ messages: [MIDIMessage], from sourceID: Int32) {
        let source = sources.first { $0.id == sourceID }
        if let device = selectedDevice, source?.deviceKey != device { return }
        let now = Date()
        for message in messages {
            counter += 1
            recent.insert(Entry(id: counter, message: message, source: source?.title ?? "MIDI", time: now), at: 0)
            if let trigger = message.trigger {
                latest[trigger] = Latest(value: message.kind == .noteOff ? 0 : message.value, time: now)
            }
            onMessage?(message, source)
        }
        if recent.count > 40 { recent.removeLast(recent.count - 40) }
    }

    func clearHistory() {
        recent.removeAll()
        latest.removeAll()
    }

    // MARK: Send

    /// Sends a note-on or CC to the chosen destination: for trying LED values. Returns false when nothing was sent.
    @discardableResult
    func send(_ trigger: MIDITrigger, value: Int) -> Bool {
        guard isRunning, let id = destinationID, let port = destinations.first(where: { $0.id == id }) else {
            error = "Choose the device to send to first."
            return false
        }
        var word = MIDIMessage.word(kind: trigger.kind, channel: trigger.channel, number: trigger.number, value: value)
        let size = 256
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<MIDIEventList>.alignment)
        defer { buffer.deallocate() }
        let list = buffer.bindMemory(to: MIDIEventList.self, capacity: 1)
        let packet = MIDIEventListInit(list, ._1_0)
        _ = MIDIEventListAdd(list, size, packet, 0, 1, &word)
        let status = MIDISendEventList(outPort, port.ref, list)
        if status != noErr { error = "Could not send to \(port.title) (error \(status))."; return false }
        error = nil
        return true
    }

    // MARK: Endpoint details

    private nonisolated static func string(_ object: MIDIObjectRef, _ property: CFString) -> String {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(object, property, &value) == noErr, let value else { return "" }
        return value.takeRetainedValue() as String
    }

    private nonisolated static func info(_ endpoint: MIDIEndpointRef) -> MIDIPortInfo? {
        guard endpoint != 0 else { return nil }
        var id: Int32 = 0
        MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &id)
        var offline: Int32 = 0
        MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyOffline, &offline)

        var entityName = "", deviceName = ""
        var entityID: Int32 = 0
        var entity = MIDIEntityRef()
        if MIDIEndpointGetEntity(endpoint, &entity) == noErr, entity != 0 {
            entityName = string(entity, kMIDIPropertyName)
            MIDIObjectGetIntegerProperty(entity, kMIDIPropertyUniqueID, &entityID)
            var device = MIDIDeviceRef()
            if MIDIEntityGetDevice(entity, &device) == noErr, device != 0 { deviceName = string(device, kMIDIPropertyName) }
        }
        return MIDIPortInfo(id: id, ref: endpoint, endpointName: string(endpoint, kMIDIPropertyName),
                            displayName: string(endpoint, kMIDIPropertyDisplayName),
                            entityName: entityName, deviceName: deviceName, online: offline == 0, entityID: entityID)
    }
}
