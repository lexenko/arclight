import Foundation

/// File-backed inputs for asset tools: bounded reads, SVG detection and SVG path extraction.
/// External paths must already have passed AuthorizationPolicy.externalFile before reading.
public enum AssetSource {
    public static let maxInlineBytes = 2 * 1024 * 1024

    public static func read(_ url: URL) throws -> Data {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            throw AssetWriter.Failure.bad("no file at \(url.path)")
        }
        let size = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
        guard size <= AssetWriter.maxBytes else {
            throw AssetWriter.Failure.bad("file is larger than \(AssetWriter.maxBytes / 1024 / 1024) MB")
        }
        return try Data(contentsOf: url)
    }

    public static func isSVG(_ data: Data) -> Bool {
        String(data: data, encoding: .utf8)?.contains("<svg") == true
    }

    public static func svgText(_ data: Data) throws -> String {
        guard let s = String(data: data, encoding: .utf8), s.contains("<svg") else {
            throw AssetWriter.Failure.bad("file is not an SVG document (no <svg> element)")
        }
        return s
    }

    public static func checkInline(_ text: String, what: String, recovery: String) throws {
        guard text.utf8.count <= maxInlineBytes else {
            throw AssetWriter.Failure.bad(
                "inline \(what) is larger than \(maxInlineBytes / 1024 / 1024) MB — \(recovery)")
        }
    }

    /// Takes the d data from an SVG file, or accepts a file that already holds raw d data.
    public static func symbolPath(fromFile data: Data) throws -> String {
        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else { throw AssetWriter.Failure.bad("file is empty or not text") }
        if text.contains("<svg") || text.contains("<path") { return try pathData(fromSVG: text) }
        return text
    }

    public static func pathData(fromSVG svg: String) throws -> String {
        let collector = PathCollector()
        let parser = XMLParser(data: Data(svg.utf8))
        parser.delegate = collector
        guard parser.parse(), !collector.ds.isEmpty else {
            throw AssetWriter.Failure.bad(
                "no <path d=…> in this SVG — pass the d data as path instead")
        }
        return collector.ds.joined(separator: " ")
    }

    private final class PathCollector: NSObject, XMLParserDelegate {
        var ds: [String] = []
        func parser(
            _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
            qualifiedName: String?, attributes attributeDict: [String: String]
        ) {
            guard elementName == "path",
                let d = attributeDict["d"]?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty
            else { return }
            ds.append(d)
        }
    }
}
