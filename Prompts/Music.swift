import Foundation

/// Existing instrumental recordings. Only these packaged files can be auditioned without an upload grant.
public enum Music: String, CaseIterable, Sendable {
    case fold, distance, stride, relay

    public var id: String { "music-" + rawValue }
    public var asset: URL {
        Bundle.module.resourceURL!.appendingPathComponent("Practice/Library/Music/\(rawValue).mp3")
    }
    public static func find(_ id: String) -> Self? { allCases.first { $0.id == id } }
}

/// Edited nonmusical recordings from Sound. Separate from the CC0 collection.
public enum GestureRecording: String, CaseIterable, Sendable {
    case keys, trace
    public var asset: URL {
        Bundle.module.resourceURL!.appendingPathComponent("Practice/Library/Gestures/\(rawValue).wav")
    }
}
