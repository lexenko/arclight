import Foundation
import os

/// Runs one command per serialized chat turn. Backends keep their own argument,
/// authentication, stream parsing and session policies.
final class ChatProcess: Sendable {
    struct Exit {
        let status: Int32
        let error: String

        func failure(_ name: String) -> ChatAPIError {
            .stream(error.isEmpty ? "\(name) exited with status \(status)" : String(error.suffix(500)))
        }
    }

    private let current = OSAllocatedUnfairLock<Process?>(initialState: nil)

    func close() {
        if let child = current.withLock({ $0 }), child.isRunning { child.terminate() }
    }

    func run(
        executable: URL, arguments: [String], directory: URL, environment: [String: String],
        input message: Data, timeout: Duration? = nil, onLine: (Data) -> Void
    ) async throws -> Exit {
        try Task.checkCancellation()
        let child = Process()
        child.executableURL = executable
        child.arguments = arguments
        child.currentDirectoryURL = directory
        child.environment = environment
        let input = Pipe(), output = Pipe(), errors = Pipe()
        child.standardInput = input
        child.standardOutput = output
        child.standardError = errors

        // Register before launch so even a command that exits immediately is observed.
        let exited = DispatchGroup()
        exited.enter()
        child.terminationHandler = { _ in exited.leave() }
        signal(SIGPIPE, SIG_IGN)
        do {
            try current.withLock {
                try child.run()
                $0 = child
            }
        } catch {
            exited.leave()
            throw error
        }
        defer { current.withLock { if $0 === child { $0 = nil } } }

        let timer = timeout.map { limit in
            Task {
                do { try await Task.sleep(for: limit) } catch { return }
                if child.isRunning { child.terminate() }
            }
        }
        defer { timer?.cancel() }

        // A CLI can fill either output pipe before reading a long prompt. Drive all
        // three concurrently and give stderr a single reader through EOF.
        async let diagnostics = Self.blocking { errors.fileHandleForReading.readDataToEndOfFile() }
        async let sent: Void = Self.blocking {
            let writer = input.fileHandleForWriting
            try? writer.write(contentsOf: message)
            try? writer.close()
        }
        let readError: Error? = await withTaskCancellationHandler {
            var failure: Error?
            do {
                for try await line in output.fileHandleForReading.bytes.lines { onLine(Data(line.utf8)) }
            } catch {
                if child.isRunning { child.terminate() }
                failure = error
            }
            // Some tools close stdout before they exit. Keep cancellation active until termination.
            await withCheckedContinuation { done in
                exited.notify(queue: .global()) { done.resume() }
            }
            return failure
        } onCancel: {
            if child.isRunning { child.terminate() }
        }
        let (data, _) = await (diagnostics, sent)
        if let readError { throw readError }
        let error = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return Exit(status: child.terminationStatus, error: error)
    }

    /// Keep synchronous pipe operations out of Swift's cooperative executor.
    private static func blocking<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            DispatchQueue.global().async { done.resume(returning: body()) }
        }
    }
}
