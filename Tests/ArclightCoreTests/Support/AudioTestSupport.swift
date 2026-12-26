import Foundation

/// AVFoundation and the synchronous tool bridge can block. Let the Swift
/// cooperative executor continue scheduling their asynchronous completions.
func offPool<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { c in
        Thread { c.resume(with: Result { try work() }) }.start()
    }
}
