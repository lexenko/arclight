import Foundation
import Testing

@testable import ArclightCore

@Suite struct ChatProcessTests {
    private let directory = FileManager.default.temporaryDirectory

    @Test func largeBidirectionalTurnDrainsAllPipesAndPreservesLineOrder() async throws {
        // Emit more than a pipe buffer on both channels before consuming the prompt.
        let script = #"""
            import sys
            sys.stderr.write("e" * 262144 + " diagnostic\n")
            sys.stderr.flush()
            sys.stdout.write("a" * 262144 + "\n")
            sys.stdout.flush()
            print(len(sys.stdin.buffer.read()))
            sys.stderr.write("last\n")
            sys.exit(17)
            """#
        var lines: [Data] = []
        let exit = try await ChatProcess().run(
            executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-c", script],
            directory: directory, environment: CLILocator.environment(),
            input: Data(repeating: 97, count: 1_048_576), timeout: .seconds(10)
        ) { lines.append($0) }
        #expect(lines.count == 2)
        #expect(lines.first?.count == 262144)
        #expect(lines.last == Data("1048576".utf8))
        #expect(exit.status == 17)
        #expect(exit.error.count == 262144 + " diagnostic\nlast".count)
        #expect(exit.failure("CLI") == .stream(String(exit.error.suffix(500))))
        #expect(exit.error.hasSuffix("diagnostic\nlast"))
    }

    @Test func launchFailureAndImmediateExitLeaveRunnerReusable() async throws {
        let process = ChatProcess()
        await #expect(throws: (any Error).self) {
            _ = try await process.run(
                executable: directory.appendingPathComponent(UUID().uuidString), arguments: [],
                directory: directory, environment: [:], input: Data()
            ) { _ in }
        }
        process.close()
        let exit = try await process.run(
            executable: URL(fileURLWithPath: "/usr/bin/false"), arguments: [], directory: directory,
            environment: [:], input: Data(repeating: 97, count: 131072)
        ) { _ in Issue.record("Unexpected output") }
        #expect(exit.status == 1)
        #expect(exit.failure("CLI") == .stream("CLI exited with status 1"))
    }

    @Test func cancellationStillStopsAChildAfterStandardOutputCloses() async throws {
        let (ready, signal) = AsyncStream<Void>.makeStream()
        let child = Task {
            defer { signal.finish() }
            return try await ChatProcess().run(
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "echo ready; exec 1>&-; exec /bin/sleep 8"],
                directory: directory, environment: [:], input: Data()
            ) { _ in signal.yield(()) }
        }
        for await _ in ready { break }
        try await Task.sleep(for: .milliseconds(100))
        child.cancel()
        do {
            let exit = try await child.value
            #expect(exit.status != 0)
        } catch is CancellationError {}
    }

    @Test func closeStopsAStreamingChildAndTheNextTurnCompletes() async throws {
        let process = ChatProcess()
        let shell = URL(fileURLWithPath: "/bin/sh")
        let interrupted = try await process.run(
            executable: shell, arguments: ["-c", "echo ready; exec /bin/sleep 8"],
            directory: directory, environment: [:], input: Data()
        ) { _ in process.close() }
        #expect(interrupted.status != 0)
        let next = try await process.run(
            executable: shell, arguments: ["-c", "exit 0"], directory: directory, environment: [:], input: Data()
        ) { _ in }
        #expect(next.status == 0)
    }
}
