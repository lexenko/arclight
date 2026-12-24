import Foundation

/// Fixed, edited Sound recordings. Only a catalogued id can resolve to a file.
public enum MotionRecording: String, CaseIterable, Sendable {
    case transfer, divide, unfold, settle, pressure

    public var id: String { "motion-" + rawValue }
    public static func find(_ id: String) -> Self? { allCases.first { $0.id == id } }
    public var asset: URL {
        Bundle.module.resourceURL!.appendingPathComponent("Practice/Library/Gestures/\(rawValue).wav")
    }
}
