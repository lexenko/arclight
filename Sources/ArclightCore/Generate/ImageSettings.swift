import Foundation

public enum ImageSettings {
    static var url: URL { AppPaths.support.appendingPathComponent("image-settings.json") }

    struct Stored: Codable { var models: FalProvider.Models?; var enabled: Bool? }

    nonisolated(unsafe) private static var memo: Stored?

    static func read() -> Stored {
        if let m = memo { return m }
        let s = JSONFile.read(Stored.self, from: url) ?? Stored()
        memo = s
        return s
    }

    static func write(_ s: Stored) {
        memo = s
        try? JSONFile.write(s, to: url, encoder: JSONEncoder())
    }

    public static var models: FalProvider.Models {
        get { read().models ?? FalProvider.Models() }
        set { var s = read(); s.models = newValue; write(s) }
    }

    public static var enabled: Bool {
        get { read().enabled ?? true }
        set { var s = read(); s.enabled = newValue; write(s) }
    }
}
