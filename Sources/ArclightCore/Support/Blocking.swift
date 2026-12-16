import Foundation

/// Bridge for synchronous CLI, media and MCP workers. Async callers should await directly.
/// One detached producer writes the result before signalling the waiting thread.
public func blocking<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
    let box = ResultBox<T>()
    let sem = DispatchSemaphore(value: 0)
    Task.detached {
        do { box.result = Result<T, Error>.success(try await work()) } catch {
            box.result = Result<T, Error>.failure(error)
        }
        sem.signal()
    }
    sem.wait()
    return try box.result!.get()
}

private final class ResultBox<T>: @unchecked Sendable {
    var result: Result<T, Error>?
    init() {}
}
