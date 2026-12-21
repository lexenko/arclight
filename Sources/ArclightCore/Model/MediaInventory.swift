import Foundation

public struct MediaInventory: Sendable {
    public init() {}
    public private(set) var used = Set<String>()
    public private(set) var texts = Set<String>()
    public private(set) var images = Set<String>()
    // Library search is conservative. Clean copies must only include actual media references.
    private(set) var assets = Set<String>()
    private(set) var audio = Set<String>()

    private mutating func require(_ path: String, audio isAudio: Bool = false) {
        guard !path.isEmpty else { return }
        collect(.string(path))
        assets.insert(path)
        if isAudio { audio.insert(path) }
    }

    public mutating func collect(_ value: JSONValue) {
        switch value {
        case .string(let path): used.insert((path as NSString).lastPathComponent)
        case .array(let values): for v in values { collect(v) }
        case .object(let values): for v in values.values { collect(v) }
        default: break
        }
    }

    private mutating func collectMedia(_ value: JSONValue, kind: FieldKind) {
        switch kind {
        case .asset:
            if let path = value.string { require(path) }
        case .object(let schema), .numberOrObject(let schema):
            for field in schema.fields {
                if let v = value[field.name] { collectMedia(v, kind: field.kind) }
            }
        case .list(let schema):
            for v in value.array ?? [] { collectMedia(v, kind: .object(schema)) }
        default: break
        }
    }

    public mutating func add(_ nodes: [Node], evaluator: Evaluator? = nil) {
        for n in nodes {
            for (key, prop) in n.props where key != "text" {
                collect(prop.json)
                guard let evaluator, let kind = Schema.field(n.type, key)?.kind else { continue }
                switch prop {
                case .value(let v):
                    let resolved = evaluator.resolve(v)
                    if n.type == "image", key == "src", let src = resolved.string,
                        let localized = evaluator.variant?.images[src]
                    {
                        require(localized)
                    } else {
                        collectMedia(resolved, kind: kind)
                    }
                case .keys(let keys): for k in keys { collectMedia(evaluator.resolve(k.v), kind: kind) }
                case .expr: break
                }
            }
            if n.type == "text", let key = n.props["text"]?.json.string, !key.isEmpty { texts.insert(key) }
            if n.type == "image", let key = n.props["src"]?.json.string, !key.isEmpty { images.insert(key) }
        }
    }

    public mutating func add(_ scene: Scene, evaluator: Evaluator? = nil) {
        add(scene.nodes, evaluator: evaluator)
        for ref in scene.sounds ?? [] { require(ref.src, audio: true) }
        if let ref = scene.audio { require(ref.src, audio: true) }
        for value in scene.theme?.values ?? [:].values { collect(value) }
    }

    public mutating func add(_ project: Project) {
        for value in project.theme.values { collect(value) }
        for variant in project.languages.values { for path in variant.images.values { require(path) } }
        for track in project.soundtrack ?? [] { require(track.src, audio: true) }
    }

    /// Scan declared visual inputs for this export. Clean copies collect all variants instead.
    static func checkVisualInputs(_ scene: Scene, project: Project, assets: URL?, expr: ExprEngine) throws {
        let evaluator = Evaluator(theme: scene.theme(over: project.theme), expr: expr)
        evaluator.variant = project.activeVariant
        var inventory = MediaInventory()
        inventory.add(scene.nodes.filter { $0.props["visible"] != .value(false) }, evaluator: evaluator)
        let missing = inventory.assets.filter { path in
            let url = AssetPath.url(path, assets: assets)
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isReadableKey, .fileSizeKey])
            else { return true }
            return values.isRegularFile != true || values.isReadable != true || (values.fileSize ?? 0) == 0
        }
        guard missing.isEmpty else {
            throw ModelError.invalid(
                "Missing or unreadable media in scene ‘\(scene.id)’ – " + missing.sorted().joined(separator: ", "))
        }
    }
}
