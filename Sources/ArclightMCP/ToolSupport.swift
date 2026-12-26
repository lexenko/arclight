import ArclightCore
import CoreGraphics
import Foundation

struct ToolError: Error, CustomStringConvertible {
    let description: String
    init(_ s: String) { description = s }
}

func text(_ s: String) -> [JSONValue] { [["type": "text", "text": .string(s)]] }

enum MediaBlock {
    static func jpeg(_ bytes: Data) -> JSONValue {
        ["type": "image", "mimeType": "image/jpeg", "data": .string(bytes.base64EncodedString())]
    }

    static func wav(_ bytes: Data) -> JSONValue {
        ["type": "audio", "mimeType": "audio/wav", "data": .string(bytes.base64EncodedString())]
    }
}

func finiteNumber(_ value: JSONValue?, _ name: String) throws -> Double {
    guard let value, case .number(let d) = value, d.isFinite else {
        throw ToolError("\(name) must be a finite number.")
    }
    return d
}

func compactJSON<T: Encodable>(_ v: T) -> String {
    JSONFormat.compactString(v) ?? "{}"
}

func schema(_ props: [String: JSONValue], required: [String] = []) -> JSONValue {
    var o: [String: JSONValue] = ["type": "object", "properties": .object(props)]
    if !required.isEmpty { o["required"] = .array(required.map { .string($0) }) }
    return .object(o)
}

func prop(_ type: String, _ desc: String? = nil, extra: [String: JSONValue] = [:]) -> JSONValue {
    var o: [String: JSONValue] = ["type": .string(type)]
    if let desc, !desc.isEmpty { o["description"] = .string(desc) }
    for (k, v) in extra { o[k] = v }
    return .object(o)
}

extension Dictionary where Key == String, Value == JSONValue {
    func str(_ k: String) throws -> String {
        guard let v = self[k]?.string, !v.isEmpty else { throw ToolError("missing '\(k)'") }
        return v
    }
}

extension MCPServer {
    /// Use identical framing in measurement sheets, auditions and A/B comparisons.
    func listeningFrames(_ times: [Double], scene: Scene, store: ProjectStore) throws -> [CGImage] {
        let renderer = try renderer()
        let (w, h) = store.project.size(for: scene)
        let scale = min(1, 320.0 / Double(max(w, h)))
        return try times.map { time in
            try renderer.image(
                scene: scene, project: store.project, assets: store.assetsURL, time: time, scale: scale)
        }
    }

    func outputURL(_ path: String, in s: ProjectStore) throws -> URL {
        let url = URL(expandingPath: path)
        guard chat else { return try authorization.externalFile(url, in: s, writing: true) }
        let root = PathGuard.resolvedPath(s.url)
        guard PathGuard.isInside(url, root: s.url) else {
            throw ToolError("in the editor's chat, files are only written inside the project: \(root)")
        }
        return url
    }
}
