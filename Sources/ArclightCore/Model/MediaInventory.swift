import Foundation

public struct MediaInventory: Sendable {
    public init() {}
    public private(set) var used = Set<String>()
    public private(set) var texts = Set<String>()
    public private(set) var images = Set<String>()

    public mutating func collect(_ value: JSONValue) {
        switch value {
        case .string(let path): used.insert((path as NSString).lastPathComponent)
        case .array(let values): for v in values { collect(v) }
        case .object(let values): for v in values.values { collect(v) }
        default: break
        }
    }

    public mutating func add(_ nodes: [Node]) {
        for n in nodes {
            for (key, prop) in n.props where key != "text" { collect(prop.json) }
            if n.type == "text", let key = n.props["text"]?.json.string, !key.isEmpty { texts.insert(key) }
            if n.type == "image", let key = n.props["src"]?.json.string, !key.isEmpty { images.insert(key) }
        }
    }

    public mutating func add(_ scene: Scene) {
        add(scene.nodes)
        for ref in scene.sounds ?? [] { collect(.string(ref.src)) }
        if let ref = scene.audio { collect(.string(ref.src)) }
        for value in scene.theme?.values ?? [:].values { collect(value) }
    }

    public mutating func add(_ project: Project) {
        for value in project.theme.values { collect(value) }
        for variant in project.languages.values { for path in variant.images.values { collect(.string(path)) } }
    }
}
