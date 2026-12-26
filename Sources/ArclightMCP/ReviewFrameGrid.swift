import ArclightCore
import Foundation

/// All review sheets use the frame boundaries of a single-scene export.
/// Validate untrusted project values before rendering or recording a review.
struct ReviewFrameGrid {
    static let sheetLimit = 9

    let duration: Double
    let fps: Double
    let count: Int

    init(duration: Double, fps: Double) throws {
        guard duration > 0, duration <= SafeNumber.maxDuration,
            fps > 0, fps <= SafeNumber.maxFPS,
            let frames = Int(exactly: (duration * fps).rounded(.up)), frames > 0
        else { throw ToolError("Invalid duration or frame rate") }
        self.duration = duration
        self.fps = fps
        count = frames
    }

    /// Up to two sheets for an ordered cut. Use integer division to preserve
    /// the original lower-frame sampling at fractional positions.
    var overview: [Double] {
        let samples = min(2 * Self.sheetLimit, count, max(4, Int(ceil(duration))))
        return (0..<samples).map { i in Double(i * (count - 1) / max(1, samples - 1)) / fps }
    }

    /// Never pad the ends of a contact window with duplicate poses.
    func contactTimes(around seconds: Double? = nil) throws -> [Double] {
        let last = count - 1
        guard let seconds else {
            // Keep the four-frame budget, but catch stray artwork at either edit boundary.
            if count <= 4 { return (0..<count).map { Double($0) / fps } }
            let third = Int((Double(last) / 3).rounded())
            return [0, third, last - third, last].map { Double($0) / fps }
        }
        guard seconds >= 0, seconds <= duration else {
            throw ToolError("around requires a time within the scene")
        }
        let center = min(last, Int((seconds * fps).rounded()))
        return (max(0, center - 2)...min(last, center + 2)).map { Double($0) / fps }
    }
}
