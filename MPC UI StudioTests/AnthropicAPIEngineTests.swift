import Foundation
import Testing
@testable import MPC_UI_Studio

// MARK: - Helpers

private func sse(_ pairs: [(String, JSON)]) -> String {
    "data: " + JSONWriter.string(.object(JSONObject(pairs: pairs)), indent: "")
        .replacingOccurrences(of: "\n", with: "")
}

private func obj(_ pairs: [(String, JSON)]) -> JSON { .object(JSONObject(pairs: pairs)) }

/// One streamed assistant message: optional text, then optional tool calls.
private func message(text: String? = nil, tools: [(id: String, name: String, input: JSON)] = []) -> [String] {
    var lines = [sse([("type", .string("message_start")), ("message", obj([("usage", obj([("input_tokens", .int(10))]))]))])]
    var index = 0
    if let text {
        lines.append(sse([("type", .string("content_block_start")), ("index", .int(index)),
                          ("content_block", obj([("type", .string("text")), ("text", .string(""))]))]))
        lines.append(sse([("type", .string("content_block_delta")), ("index", .int(index)),
                          ("delta", obj([("type", .string("text_delta")), ("text", .string(text))]))]))
        index += 1
    }
    for tool in tools {
        lines.append(sse([("type", .string("content_block_start")), ("index", .int(index)),
                          ("content_block", obj([("type", .string("tool_use")), ("id", .string(tool.id)),
                                                 ("name", .string(tool.name)), ("input", obj([]))]))]))
        // Stream the arguments in two pieces, as the API does.
        let json = JSONWriter.string(tool.input, indent: "").replacingOccurrences(of: "\n", with: "")
        let cut = json.index(json.startIndex, offsetBy: json.count / 2)
        for piece in [String(json[..<cut]), String(json[cut...])] {
            lines.append(sse([("type", .string("content_block_delta")), ("index", .int(index)),
                              ("delta", obj([("type", .string("input_json_delta")), ("partial_json", .string(piece))]))]))
        }
        index += 1
    }
    lines.append(sse([("type", .string("message_delta")),
                      ("delta", obj([("stop_reason", .string(tools.isEmpty ? "end_turn" : "tool_use"))]))]))
    lines.append(sse([("type", .string("message_stop"))]))
    return lines
}

/// Replays canned responses and records every request.
private final class Script: @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [[String]]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [[String]]) { self.responses = responses }

    /// Synchronous so the lock is never held across a suspension point.
    private func record(_ request: URLRequest) -> [String] {
        lock.withLock {
            requests.append(request)
            return responses.isEmpty ? [] : responses.removeFirst()
        }
    }

    var transport: APITransport {
        APITransport(lines: { request in
            let next = self.record(request)
            return AsyncThrowingStream { continuation in
                for line in next { continuation.yield(line) }
                continuation.finish()
            }
        })
    }

    func body(_ index: Int) throws -> JSON {
        try JSONParser.parse(try #require(requests[index].httpBody))
    }
}

private struct Sandbox {
    let root = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-api-\(UUID().uuidString)")
    var sdk: URL { root.appending(path: "sdk") }
    var projects: URL { root.appending(path: "projects") }

    init() throws {
        for dir in [sdk, root.appending(path: "mpc"), projects] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try "hello sdk".write(to: sdk.appending(path: "AGENTS.md"), atomically: true, encoding: .utf8)
    }

    var toolchain: AgentToolchain {
        AgentToolchain(builderSDK: sdk.path, mpcSDK: root.appending(path: "mpc").path, python: "/usr/bin/python3",
                       zig: "", claude: "", projects: projects.path, environment: [:], skillFolder: "")
    }

    func request(_ prompt: String, resume: String? = nil) -> AgentRequest {
        AgentRequest(prompt: prompt, workingDirectory: projects, resumeSessionID: resume, toolchain: toolchain)
    }
}

private func collect(_ engine: AnthropicAPIEngine, _ request: AgentRequest) async -> [AgentEvent] {
    var events: [AgentEvent] = []
    for await event in engine.run(request).events { events.append(event) }
    return events
}

// MARK: - Stream decoding

struct APIStreamTests {
    @Test func decodesTextAndToolCalls() throws {
        var accumulator = APIStreamAccumulator()
        var deltas: [String] = []
        let tool = (id: "toolu_1", name: "read_file", input: obj([("path", .string("/x"))]))
        for line in message(text: "Looking.", tools: [tool]) where line.hasPrefix("data:") {
            for case .textDelta(let text) in accumulator.consume(dataLine: String(line.dropFirst(5))) { deltas.append(text) }
        }
        #expect(deltas == ["Looking."])
        #expect(accumulator.stopReason == "tool_use")
        #expect(accumulator.text == "Looking.")
        let call = try #require(accumulator.toolCalls.first)
        #expect(call.id == "toolu_1" && call.name == "read_file")
        #expect(call.input["path"]?.stringValue == "/x")          // reassembled from two partial pieces
        #expect(accumulator.content.count == 2)
    }

    @Test func emptyTextBlocksAreDropped() {
        var accumulator = APIStreamAccumulator()
        for line in message(text: "", tools: []) where line.hasPrefix("data:") { _ = accumulator.consume(dataLine: String(line.dropFirst(5))) }
        #expect(accumulator.content.isEmpty)
    }

    @Test func errorEventsAreReported() {
        var accumulator = APIStreamAccumulator()
        _ = accumulator.consume(dataLine: sse([("type", .string("error")), ("error", obj([("message", .string("Overloaded"))]))]).dropFirst(5).description)
        #expect(accumulator.errorMessage == "Overloaded")
    }
}

// MARK: - Tools and boundaries

struct AgentToolsTests {
    private func tools(_ sandbox: Sandbox) -> AgentTools { AgentTools(toolchain: sandbox.toolchain, workingDirectory: sandbox.projects) }

    @Test func writesStayInsideTheProjectsFolder() async throws {
        let box = try Sandbox()
        let t = tools(box)

        let ok = await t.execute(name: "write_file", input: obj([("path", .string(box.projects.appending(path: "Demo/a.txt").path)), ("content", .string("hi"))]))
        #expect(!ok.isError)
        #expect(try String(contentsOf: box.projects.appending(path: "Demo/a.txt"), encoding: .utf8) == "hi")

        // An SDK repository is read-only.
        let sdk = await t.execute(name: "write_file", input: obj([("path", .string(box.sdk.appending(path: "evil.txt").path)), ("content", .string("x"))]))
        #expect(sdk.isError)
        #expect(!FileManager.default.fileExists(atPath: box.sdk.appending(path: "evil.txt").path))

        // Escaping with .. is caught after the path is resolved.
        let escape = await t.execute(name: "write_file", input: obj([("path", .string(box.projects.path + "/../sdk/escape.txt")), ("content", .string("x"))]))
        #expect(escape.isError)
        #expect(!FileManager.default.fileExists(atPath: box.sdk.appending(path: "escape.txt").path))
    }

    @Test func readingIsAllowedInTheSDKsButNotElsewhere() async throws {
        let box = try Sandbox()
        let t = tools(box)
        let sdk = await t.execute(name: "read_file", input: obj([("path", .string(box.sdk.appending(path: "AGENTS.md").path))]))
        #expect(sdk.text == "hello sdk" && !sdk.isError)
        let outside = await t.execute(name: "read_file", input: obj([("path", .string("/etc/hosts"))]))
        #expect(outside.isError)
    }

    @Test func editNeedsAUniqueMatch() async throws {
        let box = try Sandbox()
        let file = box.projects.appending(path: "f.txt")
        try "a b a".write(to: file, atomically: true, encoding: .utf8)
        let t = tools(box)
        let path = JSON.string(file.path)

        let ambiguous = await t.execute(name: "edit_file", input: obj([("path", path), ("old_string", .string("a")), ("new_string", .string("z"))]))
        #expect(ambiguous.isError)
        let single = await t.execute(name: "edit_file", input: obj([("path", path), ("old_string", .string("b")), ("new_string", .string("z"))]))
        #expect(!single.isError)
        let all = await t.execute(name: "edit_file", input: obj([("path", path), ("old_string", .string("a")), ("new_string", .string("y")), ("replace_all", .bool(true))]))
        #expect(!all.isError)
        #expect(try String(contentsOf: file, encoding: .utf8) == "y z y")
        let missing = await t.execute(name: "edit_file", input: obj([("path", path), ("old_string", .string("nope")), ("new_string", .string("q"))]))
        #expect(missing.isError)
    }

    @Test func installToolsAreBlocked() async throws {
        #expect(!AgentTools.isCommandAllowed("python3 tools/mpc_remote.py --yes add Demo"))
        #expect(!AgentTools.isCommandAllowed("python3 tools/MPC_LOCAL.py install"))
        #expect(AgentTools.isCommandAllowed("python3 tools/build.py Demo"))
        let result = await tools(try Sandbox()).execute(name: "run_command", input: obj([("command", .string("python3 tools/mpc_remote.py add x"))]))
        #expect(result.isError && result.text.contains("Blocked"))
    }

    @Test func commandsRunAndReportStatus() async throws {
        let t = tools(try Sandbox())
        let good = await t.execute(name: "run_command", input: obj([("command", .string("echo hello"))]))
        #expect(good.text.contains("hello") && !good.isError)
        let bad = await t.execute(name: "run_command", input: obj([("command", .string("exit 3"))]))
        #expect(bad.isError && bad.text.contains("exit status 3"))
    }

    @Test func listsFoldersWithSlashes() async throws {
        let box = try Sandbox()
        try FileManager.default.createDirectory(at: box.projects.appending(path: "Demo"), withIntermediateDirectories: true)
        let result = await tools(box).execute(name: "list_dir", input: obj([("path", .string(box.projects.path))]))
        #expect(result.text == "Demo/")
    }
}

// MARK: - The loop

struct AnthropicAPIEngineTests {

    private func engine(_ script: Script, key: String = "sk-test") -> AnthropicAPIEngine {
        AnthropicAPIEngine(apiKey: key, model: "claude-sonnet-5-5", conversations: APIConversations(), transport: script.transport)
    }

    @Test func runsATurnThatUsesAToolAndFeedsTheResultBack() async throws {
        let box = try Sandbox()
        let script = Script([
            message(text: "Reading.", tools: [(id: "toolu_1", name: "read_file", input: obj([("path", .string(box.sdk.appending(path: "AGENTS.md").path))]))]),
            message(text: "Done.")
        ])
        let events = await collect(engine(script), box.request("Look at the SDK"))

        var sawStart = false, toolSummary: String?, resultText: String?, resultError = true, text = "", finishedOK = false, exitCode: Int32?
        for event in events {
            switch event {
            case .started(let id): sawStart = id.hasPrefix("api-")
            case .toolUse(_, let name, let summary): if name == "read_file" { toolSummary = summary }
            case .toolResult(_, let summary, let isError): resultText = summary; resultError = isError
            case .textDelta(let delta): text += delta
            case .finished(_, let isError, _): finishedOK = !isError
            case .exited(let code): exitCode = code
            default: break
            }
        }
        #expect(sawStart)
        #expect(toolSummary?.hasSuffix("AGENTS.md") == true)
        #expect(resultText == "hello sdk" && !resultError)
        #expect(text == "Reading.Done.")
        #expect(finishedOK && exitCode == 0)

        // Two requests; the second carries the assistant's tool call and our result.
        #expect(script.requests.count == 2)
        let first = try script.body(0)
        #expect(script.requests[0].value(forHTTPHeaderField: "x-api-key") == "sk-test")
        #expect(script.requests[0].value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(first["stream"] == .bool(true))
        #expect(first["model"]?.stringValue == "claude-sonnet-5-5")
        #expect(first["tools"]?.arrayValue?.count == 5)
        #expect(first["system"]?[0]?["cache_control"]?["type"]?.stringValue == "ephemeral")
        #expect(first["system"]?[0]?["text"]?.stringValue?.contains("MANDATORY WORKFLOW") == true)

        let messages = try #require(try script.body(1)["messages"]?.arrayValue)
        #expect(messages.count == 3)
        #expect(messages[1]["role"]?.stringValue == "assistant")
        let result = try #require(messages[2]["content"]?[0])
        #expect(result["type"]?.stringValue == "tool_result")
        #expect(result["tool_use_id"]?.stringValue == "toolu_1")
        #expect(result["content"]?.stringValue == "hello sdk")
    }

    @Test func resumingKeepsTheConversation() async throws {
        let box = try Sandbox()
        let script = Script([message(text: "First answer."), message(text: "Second answer.")])
        let engine = engine(script)

        var sessionID: String?
        for event in await collect(engine, box.request("one")) { if case .started(let id) = event { sessionID = id } }
        _ = await collect(engine, box.request("two", resume: sessionID))

        let messages = try #require(try script.body(1)["messages"]?.arrayValue)
        #expect(messages.count == 3)                                   // user, assistant, user
        #expect(messages[0]["content"]?[0]?["text"]?.stringValue == "one")
        #expect(messages[2]["content"]?[0]?["text"]?.stringValue == "two")
    }

    @Test func theInstallToolsStayBlockedWhenTheModelAsks() async throws {
        let box = try Sandbox()
        let script = Script([
            message(tools: [(id: "toolu_9", name: "run_command", input: obj([("command", .string("python3 tools/mpc_remote.py --yes add Demo"))]))]),
            message(text: "I can't install that.")
        ])
        let events = await collect(engine(script), box.request("install it"))
        var blocked = false
        for case .toolResult(_, let summary, let isError) in events where isError && summary.contains("Blocked") { blocked = true }
        #expect(blocked)
    }

    @Test func missingKeyFailsClearly() async throws {
        let events = await collect(engine(Script([]), key: ""), try Sandbox().request("hi"))
        var message: String?
        for case .finished(let summary, let isError, _) in events where isError { message = summary }
        #expect(message?.contains("API key") == true)
    }

    @Test func httpErrorsAreReadable() async throws {
        let box = try Sandbox()
        let failing = APITransport(lines: { _ in throw APIError.http(401, "invalid x-api-key") })
        let engine = AnthropicAPIEngine(apiKey: "bad", model: "m", conversations: APIConversations(), transport: failing)
        var message: String?
        for case .finished(let summary, let isError, _) in await collect(engine, box.request("hi")) where isError { message = summary }
        #expect(message?.contains("rejected") == true)
    }

    @Test func anUnansweredToolCallIsDroppedFromHistory() {
        let history = [
            AnthropicAPIEngine.message(role: "user", content: [AnthropicAPIEngine.textBlock("hi")]),
            AnthropicAPIEngine.message(role: "assistant", content: [obj([("type", .string("tool_use")), ("id", .string("t")), ("name", .string("x")), ("input", obj([]))])])
        ]
        #expect(AnthropicAPIEngine.repaired(history).count == 1)
    }
}
