import AVFoundation
import Foundation

extension AVAssetWriter {
    /// Only finish after all inputs have been closed. If any step throws,
    /// release the writer before its caller cleans up the staging directory.
    func writeMovie(endingAt end: CMTime, append: () throws -> Void) throws {
        guard startWriting() else { throw error ?? RenderError.setup("cannot start writer") }
        defer { if status == .writing { cancelWriting() } }
        startSession(atSourceTime: .zero)
        try append()
        guard status == .writing else { throw error ?? RenderError.setup("writer failed") }
        endSession(atSourceTime: end)
        let complete = DispatchSemaphore(value: 0)
        finishWriting { complete.signal() }
        complete.wait()
        guard status == .completed else { throw error ?? RenderError.setup("export failed") }
    }
}
