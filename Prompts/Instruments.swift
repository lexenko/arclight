import Foundation

/// Only the embedded catalog can select an instrument file.
public struct InstrumentTake: Decodable, Sendable {
    public let id: String
    public let voice: String
    public let midi: Double
    public let contact: Double

    private static let folder = Bundle.module.resourceURL!.appendingPathComponent("Practice/Library/Instruments")
    public var asset: URL { Self.folder.appendingPathComponent(id + ".wav") }

    public static let all: [Self] = {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("catalog.json")),
            let rows = try? JSONDecoder().decode([Self].self, from: data)
        else { return [] }
        return rows
    }()
}
