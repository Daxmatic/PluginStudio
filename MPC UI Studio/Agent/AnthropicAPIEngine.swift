//
//  AnthropicAPIEngine.swift
//  MPC UI Studio
//
//  The agent over the Anthropic Messages API: a streaming request loop with
//  the tools from AgentTools. Same `AgentEngine` protocol as the CLI engine, so
//  nothing in the UI knows which one is running.
//
//  Differences from the CLI engine: there is no Skill tool, so the brief tells
//  the model to read the mpc-plugin-dev SKILL.md itself; and history lives in
//  memory for the life of the app (a session id resumes it).
//

import Foundation

// MARK: - Errors

nonisolated enum APIError: LocalizedError {
    case http(Int, String)
    case badResponse
    case missingKey

    var errorDescription: String? {
        switch self {
        case .missingKey: "No Anthropic API key. Add one in Setup, or switch the engine back to the Claude CLI."
        case .badResponse: "The Anthropic API returned an unreadable response."
        case .http(let code, let body):
            switch code {
            case 401: "The API key was rejected (401). Check it in Setup."
            case 429: "Rate limited (429). Wait a moment and try again."
            case 529: "The API is overloaded (529). Try again shortly."
            default: "The API returned HTTP \(code). \(body.prefix(300))"
            }
        }
    }
}

// MARK: - Transport (replaceable in tests)

nonisolated struct APITransport: Sendable {
    /// Sends the request and returns the response body line by line.
    var lines: @Sendable (URLRequest) async throws -> AsyncThrowingStream<String, Error>

    static let live = APITransport(lines: { request in
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard http.statusCode == 200 else {
            var body = ""
            for try await line in bytes.lines { body += line; if body.count > 2000 { break } }
            throw APIError.http(http.statusCode, body)
        }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await line in bytes.lines { continuation.yield(line) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    })
}

// MARK: - Conversation memory

actor APIConversations {
    private var histories: [String: [JSON]] = [:]
    func history(_ id: String) -> [JSON] { histories[id] ?? [] }
    func set(_ id: String, _ messages: [JSON]) { histories[id] = messages }
}

// MARK: - Stream decoding

/// Collects one streamed assistant message from server-sent events.
nonisolated struct APIStreamAccumulator {
    struct Block {
        var type: String
        var id = ""
        var name = ""
        var text = ""
        var json = ""
    }

    private var blocks: [Int: Block] = [:]
    private(set) var stopReason: String?
    private(set) var errorMessage: String?

    /// Feed the payload of one `data:` line. Returns events to show while the message streams.
    mutating func consume(dataLine: String) -> [AgentEvent] {
        guard let json = try? JSONParser.parse(dataLine.trimmingCharacters(in: .whitespaces)),
              let type = json["type"]?.stringValue else { return [] }
        switch type {
        case "content_block_start":
            guard let index = json["index"]?.intValue, let block = json["content_block"] else { return [] }
            blocks[index] = Block(type: block["type"]?.stringValue ?? "", id: block["id"]?.stringValue ?? "",
                                  name: block["name"]?.stringValue ?? "")
        case "content_block_delta":
            guard let index = json["index"]?.intValue, let delta = json["delta"] else { return [] }
            switch delta["type"]?.stringValue {
            case "text_delta":
                guard let text = delta["text"]?.stringValue else { return [] }
                blocks[index, default: Block(type: "text")].text += text
                return [.textDelta(text)]
            case "input_json_delta":
                blocks[index, default: Block(type: "tool_use")].json += delta["partial_json"]?.stringValue ?? ""
            default: break
            }
        case "message_delta":
            if let reason = json["delta"]?["stop_reason"]?.stringValue { stopReason = reason }
        case "error":
            errorMessage = json["error"]?["message"]?.stringValue ?? "The API reported an error."
        default: break
        }
        return []
    }

    private var ordered: [Block] { blocks.keys.sorted().compactMap { blocks[$0] } }

    /// The assistant message content to store in the history. Empty text blocks are dropped (the API rejects them).
    var content: [JSON] {
        ordered.compactMap { block in
            switch block.type {
            case "text":
                return block.text.isEmpty ? nil : .object(JSONObject(pairs: [("type", .string("text")), ("text", .string(block.text))]))
            case "tool_use":
                return .object(JSONObject(pairs: [("type", .string("tool_use")), ("id", .string(block.id)),
                                                  ("name", .string(block.name)), ("input", Self.input(of: block))]))
            default: return nil
            }
        }
    }

    var toolCalls: [(id: String, name: String, input: JSON)] {
        ordered.filter { $0.type == "tool_use" }.map { ($0.id, $0.name, Self.input(of: $0)) }
    }

    var text: String { ordered.filter { $0.type == "text" }.map(\.text).joined() }

    private static func input(of block: Block) -> JSON {
        let trimmed = block.json.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .object(JSONObject(pairs: [])) }
        return (try? JSONParser.parse(trimmed)) ?? .object(JSONObject(pairs: []))
    }
}

// MARK: - Engine

nonisolated struct AnthropicAPIEngine: AgentEngine {
    let apiKey: String
    let model: String
    let conversations: APIConversations
    var transport: APITransport = .live
    var maxTurns = 60
    var maxTokens = 16_000

    var displayName: String { "Anthropic API · \(model)" }

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    func run(_ request: AgentRequest) -> (events: AsyncStream<AgentEvent>, cancel: @Sendable () -> Void) {
        let box = TaskBox()
        let events = AsyncStream<AgentEvent> { continuation in
            let task = Task {
                await loop(request, continuation)
                continuation.finish()
            }
            box.set(task)
            continuation.onTermination = { _ in task.cancel() }
        }
        return (events, { box.cancel() })
    }

    // MARK: Loop

    private func loop(_ request: AgentRequest, _ continuation: AsyncStream<AgentEvent>.Continuation) async {
        guard !apiKey.isEmpty else {
            continuation.yield(.finished(summary: APIError.missingKey.localizedDescription, isError: true, costUSD: nil))
            return
        }
        let sessionID = request.resumeSessionID ?? "api-" + UUID().uuidString
        continuation.yield(.started(sessionID: sessionID))

        var messages = await conversations.history(sessionID)
        messages.append(Self.message(role: "user", content: [Self.textBlock(request.prompt)]))
        let tools = AgentTools(toolchain: request.toolchain, workingDirectory: request.workingDirectory)
        let system = Self.systemPrompt(request.toolchain)

        var finalText = ""
        var failure: String?

        turns: for _ in 0..<maxTurns {
            if Task.isCancelled { break }
            do {
                let urlRequest = try makeRequest(system: system, messages: messages)
                var stream = APIStreamAccumulator()
                for try await line in try await transport.lines(urlRequest) {
                    guard line.hasPrefix("data:") else { continue }
                    for event in stream.consume(dataLine: String(line.dropFirst(5))) { continuation.yield(event) }
                }
                if let message = stream.errorMessage { failure = message; break turns }

                messages.append(Self.message(role: "assistant", content: stream.content))
                finalText = stream.text

                guard stream.stopReason == "tool_use", !stream.toolCalls.isEmpty else {
                    if stream.stopReason == "max_tokens" { failure = "The reply was cut off at the token limit. Ask the agent to continue." }
                    break turns
                }

                var results: [JSON] = []
                for call in stream.toolCalls {
                    continuation.yield(.toolUse(id: call.id, name: call.name, summary: tools.summary(name: call.name, input: call.input)))
                    let output = await tools.execute(name: call.name, input: call.input)
                    continuation.yield(.toolResult(id: call.id, summary: String(output.text.prefix(1200)), isError: output.isError))
                    var pairs: [(String, JSON)] = [("type", .string("tool_result")), ("tool_use_id", .string(call.id)),
                                                   ("content", .string(String(output.text.prefix(AgentTools.maxOutput))))]
                    if output.isError { pairs.append(("is_error", .bool(true))) }
                    results.append(.object(JSONObject(pairs: pairs)))
                }
                messages.append(Self.message(role: "user", content: results))
            } catch is CancellationError {
                break turns
            } catch {
                failure = error.localizedDescription
                break turns
            }
        }

        // An interrupted turn can leave a tool_use without its result, which the API rejects next time.
        messages = Self.repaired(messages)
        await conversations.set(sessionID, messages)

        if let failure {
            continuation.yield(.finished(summary: failure, isError: true, costUSD: nil))
        } else if !Task.isCancelled {
            continuation.yield(.finished(summary: finalText, isError: false, costUSD: nil))
        }
        continuation.yield(.exited(failure == nil ? 0 : 1))
    }

    // MARK: Request

    func makeRequest(system: String, messages: [JSON]) throws -> URLRequest {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        // The breakpoint on the system block caches the tools and the brief between turns.
        let systemBlock = JSON.object(JSONObject(pairs: [
            ("type", .string("text")), ("text", .string(system)),
            ("cache_control", .object(JSONObject(pairs: [("type", .string("ephemeral"))])))
        ]))
        let body = JSON.object(JSONObject(pairs: [
            ("model", .string(model)),
            ("max_tokens", .int(maxTokens)),
            ("stream", .bool(true)),
            ("system", .array([systemBlock])),
            ("tools", .array(AgentTools.definitions)),
            ("messages", .array(messages))
        ]))
        request.httpBody = Data(JSONWriter.string(body).utf8)
        return request
    }

    static func systemPrompt(_ tc: AgentToolchain) -> String {
        AgentBrief.systemPrompt(tc) + """


        HOW YOU RUN (API engine)
        - Your tools are read_file, write_file, edit_file, list_dir and run_command. There is no Skill tool.\
        \(tc.skillFolder.isEmpty ? "" : " Read \(tc.skillFolder)/SKILL.md with read_file first and follow it as the mpc-plugin-dev skill.")
        - Use absolute paths. You can read the SDKs, the skill (if any) and the projects folder, but you can write only inside \(tc.projects).
        - Run the SDK's python tools with run_command, using the python3 and Zig paths above.
        """
    }

    // MARK: Message helpers

    static func textBlock(_ text: String) -> JSON {
        .object(JSONObject(pairs: [("type", .string("text")), ("text", .string(text))]))
    }

    static func message(role: String, content: [JSON]) -> JSON {
        .object(JSONObject(pairs: [("role", .string(role)), ("content", .array(content))]))
    }

    /// Drop a trailing assistant message whose tool calls were never answered.
    static func repaired(_ messages: [JSON]) -> [JSON] {
        guard let last = messages.last, last["role"]?.stringValue == "assistant",
              (last["content"]?.arrayValue ?? []).contains(where: { $0["type"]?.stringValue == "tool_use" }) else { return messages }
        return Array(messages.dropLast())
    }
}

private nonisolated final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    func set(_ task: Task<Void, Never>) { lock.lock(); self.task = task; lock.unlock() }
    func cancel() { lock.lock(); let t = task; lock.unlock(); t?.cancel() }
}
