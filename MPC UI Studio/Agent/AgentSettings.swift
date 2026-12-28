//
//  AgentSettings.swift
//  MPC UI Studio
//
//  Which engine drives the agent, which model the API engine uses, and where
//  the API key lives (the Keychain, never a file or UserDefaults).
//

import Foundation
import Observation

@Observable
final class AgentSettings {

    enum Engine: String, CaseIterable, Identifiable {
        case cli = "Claude CLI", api = "Anthropic API"
        var id: String { rawValue }
    }

    static let models: [(id: String, name: String)] = [
        ("claude-opus-5-5", "Opus 5.5 — most capable"),
        ("claude-sonnet-5-5", "Sonnet 5.5 — fast and strong"),
        ("claude-haiku-5-5", "Haiku 5.5 — fastest"),
        ("claude-fable-5-2", "Fable 5.2")
    ]

    private static let keyAccount = "anthropic-api-key"

    var engine: Engine {
        didSet { UserDefaults.standard.set(engine.rawValue, forKey: "agent.engine") }
    }
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "agent.model") }
    }
    private(set) var hasAPIKey: Bool
    /// Imported AGENTS.md files, each switchable on its own.
    let instructions = AgentInstructions()

    init() {
        let defaults = UserDefaults.standard
        engine = Engine(rawValue: defaults.string(forKey: "agent.engine") ?? "") ?? .cli
        model = defaults.string(forKey: "agent.model") ?? Self.models[0].id
        hasAPIKey = Keychain.read(Self.keyAccount) != nil
    }

    var apiKey: String? { Keychain.read(Self.keyAccount) }

    func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.write(trimmed, account: Self.keyAccount)
        hasAPIKey = !trimmed.isEmpty
    }

    func clearAPIKey() {
        Keychain.delete(Self.keyAccount)
        hasAPIKey = false
    }
}
