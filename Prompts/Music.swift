import Foundation

/// Existing instrumental recordings. Only these packaged files can be auditioned without an upload grant.
public enum Music: String, CaseIterable, Sendable {
    case fold, distance, stride

    public var id: String { "music-" + rawValue }
    public var asset: URL {
        Bundle.module.resourceURL!.appendingPathComponent("Practice/Library/Music/\(rawValue).mp3")
    }
    public static func find(_ id: String) -> Self? { allCases.first { $0.id == id } }
}
