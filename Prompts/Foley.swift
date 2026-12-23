import Foundation

/// Only entries in the signed bundle can supply a recording. A project or search result
/// cannot choose a file path.
public enum Foley {
    private static let root = Bundle.module.resourceURL!.appendingPathComponent("Practice/Library/Foley")
    public struct Recording: Decodable, Sendable {
        public let id: String
        public let description: String
        public let keywords: [String]
        public let duration: Double
        public let contact: Double?
        public let events: String?
        public let original: String
        public let creator: String
        public let url: String
        public let start: Double
        public let license: String
        public let derivedFrom: String?
        public let processing: String?

        public var asset: URL {
            Foley.root.appendingPathComponent(String(id.dropFirst("foley-".count))).appendingPathExtension("wav")
        }
    }

    public static let recordings: [Recording] = {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("catalog.json")),
            let rows = try? JSONDecoder().decode([Recording].self, from: data)
        else { return [] }
        return rows
    }()
}
