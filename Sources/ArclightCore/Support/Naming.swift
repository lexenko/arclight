import Foundation

public enum Naming {
    public static let ascii = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789")

    public static func slug(
        _ s: String, keeping kept: CharacterSet = .alphanumerics, maxWords: Int = .max, maxLength: Int = .max,
        fallback: String = ""
    ) -> String {
        let words = s.lowercased().components(separatedBy: kept.inverted).filter { !$0.isEmpty }
        let joined = words.prefix(maxWords).joined(separator: "-")
        return joined.isEmpty ? fallback : String(joined.prefix(maxLength))
    }

    public static func latin(_ s: String) -> String {
        let latin =
            s.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? s
        return String(latin.unicodeScalars.filter(\.isASCII).map(Character.init))
    }

    public static func unique(_ base: String, taken: (String) -> Bool) -> String {
        if !taken(base) { return base }
        var k = 2
        while taken("\(base)-\(k)") { k += 1 }
        return "\(base)-\(k)"
    }

    public static func unique(_ base: String, in ids: Set<String>) -> String {
        unique(base) { ids.contains($0) }
    }

    public static func freeFile(_ base: String, ext: String, in folder: URL) -> String {
        unique(base) { FileManager.default.fileExists(atPath: folder.appendingPathComponent("\($0).\(ext)").path) }
            + ".\(ext)"
    }
}
