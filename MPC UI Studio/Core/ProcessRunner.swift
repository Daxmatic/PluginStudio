//
//  ProcessRunner.swift
//  MPC UI Studio
//
//  Async wrapper around Process for the SDK tools, Zig, Python and the
//  claude CLI.  A GUI app inherits a tiny PATH, so every child process gets
//  the usual Homebrew/Python/Zig locations prepended.
//

import Foundation

nonisolated struct ProcessResult: Sendable {
    let status: Int32
    let output: String
    let error: String
    var ok: Bool { status == 0 }
    /// stdout followed by stderr, trimmed — handy for one-line diagnostics.
    var combined: String {
        (output + (error.isEmpty ? "" : "\n" + error)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

nonisolated enum ProcessEvent: Sendable {
    case stdout(String)
    case stderr(String)
    case exit(Int32)
}

/// Lets the caller cancel a streaming process.
nonisolated final class ProcessHandle: @unchecked Sendable {
    fileprivate let process = Process()
    func terminate() { if process.isRunning { process.terminate() } }
    var isRunning: Bool { process.isRunning }
}

/// Splits arbitrary data chunks into complete lines.
nonisolated private final class LineBuffer: @unchecked Sendable {
    private var pending = Data()
    private let lock = NSLock()

    func feed(_ data: Data) -> [String] {
        lock.lock(); defer { lock.unlock() }
        pending.append(data)
        var lines: [String] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            let lineData = pending[pending.startIndex..<newline]
            lines.append(String(decoding: lineData, as: UTF8.self))
            pending = Data(pending[pending.index(after: newline)...])
        }
        return lines
    }

    func flush() -> String? {
        lock.lock(); defer { lock.unlock() }
        guard !pending.isEmpty else { return nil }
        defer { pending.removeAll() }
        return String(decoding: pending, as: UTF8.self)
    }
}

nonisolated enum ProcessRunner {

    /// PATH that finds Homebrew, pyenv shims, Zig and the claude CLI.
    static func environment(adding extra: [String: String] = [:]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extraPaths = [
            "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin",
            "\(home)/.local/bin", "\(home)/.pyenv/shims", "\(home)/.cargo/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin"
        ]
        let existing = env["PATH"]?.split(separator: ":").map(String.init) ?? []
        var seen = Set<String>()
        env["PATH"] = (extraPaths + existing).filter { seen.insert($0).inserted }.joined(separator: ":")
        for (key, value) in extra { env[key] = value }
        return env
    }

    /// Run to completion and collect output.
    static func run(
        executable: String,
        arguments: [String] = [],
        directory: URL? = nil,
        environment extra: [String: String] = [:],
        stdin: String? = nil
    ) async -> ProcessResult {
        let (stream, _) = start(executable: executable, arguments: arguments, directory: directory,
                                environment: extra, stdin: stdin)
        var out = "", err = "", status: Int32 = -1
        for await event in stream {
            switch event {
            case .stdout(let line): out += line + "\n"
            case .stderr(let line): err += line + "\n"
            case .exit(let code): status = code
            }
        }
        return ProcessResult(status: status, output: out, error: err)
    }

    /// Run a command through the user's login shell (picks up their PATH and
    /// version managers).  Use for detection only.
    static func login(_ command: String) async -> ProcessResult {
        await run(executable: "/bin/zsh", arguments: ["-lc", command])
    }

    /// Start a process and stream its output line by line.
    @discardableResult
    static func start(
        executable: String,
        arguments: [String] = [],
        directory: URL? = nil,
        environment extra: [String: String] = [:],
        stdin: String? = nil
    ) -> (AsyncStream<ProcessEvent>, ProcessHandle) {
        let handle = ProcessHandle()
        let stream = AsyncStream<ProcessEvent> { continuation in
            let process = handle.process
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.currentDirectoryURL = directory
            process.environment = environment(adding: extra)

            let outPipe = Pipe(), errPipe = Pipe(), inPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            process.standardInput = inPipe

            // One blocking reader per pipe. The exit event waits for both readers to reach
            // end of file, so no output can arrive after .exit (the old readability handlers
            // could still be mid-yield when the process ended and lose the last lines).
            let readers = DispatchGroup()
            func pump(_ pipe: Pipe, _ event: @escaping @Sendable (String) -> ProcessEvent) {
                readers.enter()
                DispatchQueue.global().async {
                    let buffer = LineBuffer()
                    let reading = pipe.fileHandleForReading
                    while true {
                        let data = reading.availableData
                        if data.isEmpty { break }
                        for line in buffer.feed(data) { continuation.yield(event(line)) }
                    }
                    if let tail = buffer.flush() { continuation.yield(event(tail)) }
                    readers.leave()
                }
            }
            pump(outPipe) { .stdout($0) }
            pump(errPipe) { .stderr($0) }

            process.terminationHandler = { proc in
                readers.wait()
                continuation.yield(.exit(proc.terminationStatus))
                continuation.finish()
            }

            continuation.onTermination = { @Sendable _ in
                if handle.process.isRunning { handle.process.terminate() }
            }

            do {
                try process.run()
                if let stdin, let data = stdin.data(using: .utf8) {
                    inPipe.fileHandleForWriting.write(data)
                }
                try? inPipe.fileHandleForWriting.close()
            } catch {
                // Closing our write ends lets the readers see end of file.
                try? outPipe.fileHandleForWriting.close()
                try? errPipe.fileHandleForWriting.close()
                readers.wait()
                continuation.yield(.stderr("Failed to launch \(executable): \(error.localizedDescription)"))
                continuation.yield(.exit(127))
                continuation.finish()
            }
        }
        return (stream, handle)
    }
}
