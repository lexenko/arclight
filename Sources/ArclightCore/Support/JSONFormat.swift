import Foundation

public enum JSONFormat {
    public static func pretty() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    public static func compact() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }

    public static func wire() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.withoutEscapingSlashes]
        return e
    }

    public static func compactString<T: Encodable>(_ value: T) -> String? {
        (try? compact().encode(value)).map { String(decoding: $0, as: UTF8.self) }
    }
}

public enum JSONFile {
    public static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    public static func write<T: Encodable>(_ value: T, to url: URL, encoder: JSONEncoder = JSONFormat.pretty()) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}

public enum JSONL {
    @discardableResult
    public static func append<T: Encodable>(
        _ value: T, to url: URL, encoder: JSONEncoder = JSONFormat.compact()
    ) -> UInt64? {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        guard let line = try? encoder.encode(value), let h = try? FileHandle(forWritingTo: url) else { return nil }
        h.seekToEndOfFile()
        h.write(line + Data("\n".utf8))
        let size = h.offsetInFile
        try? h.close()
        return size
    }
}
