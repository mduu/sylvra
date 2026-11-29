import Foundation

/// Errors thrown when running external tools.
public enum ProcessRunnerError: Error, Equatable, Sendable {
    /// The executable could not be found in any known location.
    case executableNotFound(String)
    /// The process exited with a non-zero status.
    case failed(exitCode: Int32, standardError: String)
}

/// Runs child processes with `Foundation.Process`.
///
/// Arguments are passed as an array, never through a shell, so values coming from GitHub
/// (branch names, titles, paths) cannot inject commands.
public struct SystemProcessRunner: ProcessRunning {
    public init() {}

    public func run(
        _ executable: URL, arguments: [String], workingDirectory: URL?, input: Data?
    ) async throws -> ProcessResult {
        let box = ProcessBox()
        let invocation = ProcessLogEntry.Invocation(
            executable: executable, arguments: arguments, workingDirectory: workingDirectory, input: input,
            started: .now)
        do {
            let result = try await withTaskCancellationHandler {
                try await launch(
                    executable, arguments: arguments, workingDirectory: workingDirectory, input: input, box: box)
            } onCancel: {
                box.terminate()
            }
            CommandLog.record(
                ProcessLogEntry.make(
                    invocation, result: .success(result), isCancelled: Task.isCancelled))
            return result
        } catch {
            CommandLog.record(
                ProcessLogEntry.make(
                    invocation, result: .failure(error), isCancelled: Task.isCancelled))
            throw error
        }
    }

    private func launch(
        _ executable: URL, arguments: [String], workingDirectory: URL?, input: Data?, box: ProcessBox
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.currentDirectoryURL = workingDirectory
            process.environment = ExecutableLocator.environment

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            let stdin = input.map { _ in Pipe() }
            if let stdin { process.standardInput = stdin } else { process.standardInput = FileHandle.nullDevice }

            // Read the pipes concurrently so large outputs cannot block the child process.
            let outputBuffer = PipeBuffer(pipe: stdout)
            let errorBuffer = PipeBuffer(pipe: stderr)

            process.terminationHandler = { finished in
                let result = ProcessResult(
                    exitCode: finished.terminationStatus,
                    standardOutput: outputBuffer.finish(),
                    standardError: errorBuffer.finish()
                )
                continuation.resume(returning: result)
            }

            do {
                // Cancelled before the start: don't start at all.
                guard !box.isCancelled else { throw CancellationError() }
                try process.run()
                // Only a running process may be terminated (`terminate()` on one that never ran raises an
                // Objective-C exception and aborts the app), so the box learns of it after the start.
                box.set(process)
                if let stdin, let input {
                    DispatchQueue.global(qos: .userInitiated).async {
                        // `write(contentsOf:)` throws instead of raising when the child already exited
                        // (SIGPIPE itself is ignored at app start, see `ProcessSignals`).
                        try? stdin.fileHandleForWriting.write(contentsOf: input)
                        try? stdin.fileHandleForWriting.close()
                    }
                }
            } catch {
                // The readers wait for the end of their pipes; without a child, only closing the write ends
                // brings it.
                try? stdout.fileHandleForWriting.close()
                try? stderr.fileHandleForWriting.close()
                continuation.resume(throwing: error)
            }
        }
    }
}

extension ProcessRunning {
    /// Runs a tool found via `ExecutableLocator` and returns its trimmed standard output.
    /// Throws `ProcessRunnerError.failed` for non-zero exit codes.
    public func output(of tool: String, arguments: [String], workingDirectory: URL? = nil) async throws -> String {
        guard let executable = ExecutableLocator.locate(tool) else {
            throw ProcessRunnerError.executableNotFound(tool)
        }
        let result = try await run(executable, arguments: arguments, workingDirectory: workingDirectory)
        guard result.exitCode == 0 else {
            throw ProcessRunnerError.failed(exitCode: result.exitCode, standardError: result.standardError)
        }
        return result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Collects a pipe's output on a background queue, reading it to the end in one place.
///
/// A single reader matters: with a readability handler plus a final read, a chunk the handler had already taken
/// could be appended after `finish()` returned, and that output was lost.
private final class PipeBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let done = DispatchGroup()

    init(pipe: Pipe) {
        let handle = pipe.fileHandleForReading
        done.enter()
        // A thread of its own, not the dispatch pool: the read blocks until the end, and many runs at once
        // must not use up the pool the termination handlers wait on.
        let reader = Thread { [self] in
            let all = handle.readDataToEndOfFile()
            lock.lock()
            data = all
            lock.unlock()
            done.leave()
        }
        reader.qualityOfService = .userInitiated
        reader.start()
    }

    /// Waits until the pipe reached its end (the process and its children closed it) and returns the output.
    func finish() -> String {
        done.wait()
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)  // lossy: never drop non-UTF-8 output
    }
}

/// Holds the running process so a task cancellation can terminate it.
private final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Takes the process once it runs; terminates it right away if the run was cancelled in the meantime.
    func set(_ process: Process) {
        lock.lock()
        self.process = process
        let cancelled = cancelled
        lock.unlock()
        if cancelled, process.isRunning { process.terminate() }
    }

    func terminate() {
        lock.lock()
        cancelled = true
        let process = process
        lock.unlock()
        if process?.isRunning == true { process?.terminate() }
    }
}

/// Process-wide signal setup: writing to a pipe whose reader exited must not kill the app.
public enum ProcessSignals {
    public static func ignoreBrokenPipes() {
        signal(SIGPIPE, SIG_IGN)
    }
}
