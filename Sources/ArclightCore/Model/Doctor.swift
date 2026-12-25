import Foundation

public struct Problem: Equatable, Sendable, Identifiable {
    public enum Severity: String, Sendable { case error, warning }
    public var severity: Severity
    public var kind: String
    public var scene: String
    public var node: String?
    public var message: String
    public var id: String { "\(scene)|\(node ?? "")|\(message)" }
    public var line: String { "\(severity.rawValue) [\(kind)] \(scene)\(node.map { "/" + $0 } ?? ""): \(message)" }
}

public enum Doctor {
    public static func report(_ problems: [Problem]) -> String {
        problems.isEmpty ? "no problems" : problems.map(\.line).joined(separator: "\n")
    }

    public static func check(_ store: ProjectStore, expr: ExprEngine = ExprEngine()) -> [Problem] {
        var out: [Problem] = []
        for track in Set((store.project.soundtrack ?? []).map(\.src)).sorted() {
            let src = store.assetsURL.appendingPathComponent(track)
            guard let info = SceneAudio.info(src), info.duration > 0 else {
                out.append(
                    Problem(
                        severity: .error, kind: "asset", scene: "project", node: nil,
                        message: "soundtrack '\(track)' missing or unreadable in assets/"))
                continue
            }
        }
        return out + checkScenes(store.orderedScenes, in: store, expr: expr)
    }

    /// A direction card can refer to drafts, which are excluded from normal project checks.
    public static func checkScenes(_ scenes: [Scene], in store: ProjectStore, expr: ExprEngine) -> [Problem] {
        var out: [Problem] = []
        for scene in scenes {
            let theme = scene.theme(over: store.project.theme)
            let ev = Evaluator(theme: theme, expr: expr)
            for i in Validator.validate(scene, expr: expr) {
                out.append(
                    Problem(
                        severity: .error, kind: i.isExpression ? "expression" : "schema", scene: scene.id,
                        node: i.node, message: i.message))
            }
            func tokens(_ v: JSONValue, into set: inout Set<String>) {
                switch v {
                case .string(let s) where s.hasPrefix("$") && s.count > 1:
                    var name = String(s.dropFirst())
                    if theme[name] == nil, let (base, _) = Evaluator.alphaSuffix(s) { name = String(base.dropFirst()) }
                    set.insert(name)
                case .array(let a): a.forEach { tokens($0, into: &set) }
                case .object(let o): o.values.forEach { tokens($0, into: &set) }
                default: break
                }
            }
            func propTokens(_ p: Prop?) -> Set<String> {
                var set = Set<String>()
                switch p {
                case .value(let v)?: tokens(v, into: &set)
                case .keys(let ks)?: ks.forEach { tokens($0.v, into: &set) }
                default: break
                }
                return set
            }
            for (name, p) in [
                ("background", scene.background), ("camera", scene.camera), ("fog", scene.fog), ("post", scene.post),
                ("ambientSky", scene.ambientSky), ("ambientGround", scene.ambientGround),
            ] {
                for t in propTokens(p).sorted() where theme[t] == nil {
                    out.append(
                        Problem(
                            severity: .warning, kind: "token", scene: scene.id, node: nil,
                            message: "\(name) uses $\(t), which is not in the theme"))
                }
            }
            for n in scene.nodes {
                var used = Set<String>()
                for (key, p) in n.props {
                    let names = propTokens(p)
                    if n.type == "text", key == "text" {
                        // A dollar sign also introduces literal prices and animated counters.
                        // Keep checking named text tokens and every non-copy property.
                        used.formUnion(
                            names.filter { name in
                                let amount = name.drop(while: { $0.isWhitespace || $0 == "-" || $0 == "+" })
                                return amount.first?.isNumber != true && !amount.hasPrefix("{v}")
                            })
                    } else {
                        used.formUnion(names)
                    }
                }
                for t in used.sorted() where theme[t] == nil {
                    out.append(
                        Problem(
                            severity: .warning, kind: "token", scene: scene.id, node: n.id,
                            message: "uses $\(t), which is not in the theme"))
                }
                if n.type == "text" {
                    let f = fontName(of: n, evaluator: ev)
                    if !f.isEmpty, !f.hasPrefix("$"), !Fonts.exists(f) {
                        out.append(
                            Problem(
                                severity: .warning, kind: "font", scene: scene.id, node: n.id,
                                message:
                                    "font '\(f)' is not installed — falls back to Helvetica (add it to the project's fonts/ folder)"
                            ))
                    }
                }
                func resolved(_ key: String) -> JSONValue? {
                    guard case .value(let v)? = n.props[key] else { return nil }
                    return ev.resolve(v)
                }
                checkArtwork(
                    n, src: resolved("src"), symbol: resolved("symbol"), items: resolved("items"),
                    scene: scene, store: store, into: &out)
            }
            if let a = scene.audio, !a.src.isEmpty, !exists(a.src, store) {
                out.append(
                    Problem(
                        severity: .error, kind: "asset", scene: scene.id, node: nil,
                        message: "audio '\(a.src)' not found in assets/"))
            }
            for a in scene.sounds ?? [] where !a.src.isEmpty && !exists(a.src, store) {
                out.append(
                    Problem(
                        severity: .error, kind: "asset", scene: scene.id, node: nil,
                        message: "sound '\(a.id ?? a.src)': '\(a.src)' not found in assets/"))
            }
        }
        return out
    }

    /// Validate only artwork visible in the frames the user will actually see.
    public static func previewProblems(
        _ scene: Scene, times: [Double], in store: ProjectStore, expr: ExprEngine
    ) -> [Problem] {
        let artwork: Set<String> = ["image", "model", "symbol", "repeater"]
        guard scene.nodes.contains(where: { artwork.contains($0.type) }) else { return [] }
        let ev = Evaluator(theme: scene.theme(over: store.project.theme), expr: expr)
        ev.fps = scene.fps ?? store.project.fps
        ev.variant = store.project.activeVariant
        var previous: [String: [JSONValue?]] = [:]
        var out: [Problem] = []
        for t in times {
            for n in ev.evaluate(scene, T: t)
            where n.opacity > 0.0001 && artwork.contains(n.node.type) {
                var items = n.props["items"]
                if n.node.type == "repeater", let variants = items?.array?.compactMap(\.object),
                    variants.contains(where: { $0["src"] != nil || $0["symbol"] != nil })
                {
                    // Visibility and variant can change per instance and per frame.
                    // Retain original indices so diagnostics still point to the right item.
                    let instances = InstanceLayout.build(
                        n, items: variants, evaluator: ev, T: t, duration: scene.duration)
                    let used = Set(instances.lazy.filter { $0.opacity > 0.001 }.map(\.variant))
                    items = .array(variants.enumerated().map { used.contains($0.offset) ? .object($0.element) : .null })
                }
                let refs = [n.props["src"], n.props["symbol"], items]
                if previous[n.node.id] == refs { continue }
                previous[n.node.id] = refs
                checkArtwork(
                    n.node, src: n.props["src"], symbol: n.props["symbol"], items: items,
                    scene: scene, store: store, preview: true, into: &out)
            }
            if !out.isEmpty { break }
        }
        return out
    }

    private static func checkArtwork(
        _ n: Node, src: JSONValue?, symbol: JSONValue?, items: JSONValue?,
        scene: Scene, store: ProjectStore, preview: Bool = false, into out: inout [Problem]
    ) {
        if preview, n.type == "model" || n.type == "image", src?.string?.isEmpty != false {
            out.append(
                Problem(
                    severity: .error, kind: "asset", scene: scene.id, node: n.id,
                    message: "\(n.type) layer needs an asset in src"))
        } else if let src = src?.string, !src.isEmpty, !exists(src, store) {
            let kind = n.type == "model" ? "model" : "image"
            out.append(
                Problem(
                    severity: .error, kind: "asset", scene: scene.id, node: n.id,
                    message: "\(kind) '\(src)' not found in assets/"))
        }
        if n.type == "symbol" {
            let sym = symbol?.string ?? Schema.defaultSymbol
            if preview || !sym.hasPrefix("$"), !Symbols.exists(sym, project: store.url) {
                out.append(
                    Problem(
                        severity: .error, kind: "symbol", scene: scene.id, node: n.id,
                        message: "symbol '\(sym)' not found (see symbol_list) — the layer draws nothing"))
            }
        }
        if n.type == "repeater", let items {
            for (k, item) in (items.array ?? []).enumerated() {
                if let src = item["src"]?.string, !exists(src, store) {
                    out.append(
                        Problem(
                            severity: .error, kind: "asset", scene: scene.id, node: n.id,
                            message: "items[\(k)] image '\(src)' not found"))
                }
                if let sym = item["symbol"]?.string, preview || !sym.hasPrefix("$"),
                    !Symbols.exists(sym, project: store.url)
                {
                    out.append(
                        Problem(
                            severity: .error, kind: "symbol", scene: scene.id, node: n.id,
                            message: "items[\(k)] symbol '\(sym)' not found (see symbol_list)"))
                }
            }
        }
    }

    public static func fontName(of n: Node, evaluator ev: Evaluator) -> String {
        n.props["font"].map { ev.value($0, t: 0, T: 0) }?.string ?? ev.resolve("$display").string ?? ""
    }

    static func exists(_ src: String, _ store: ProjectStore) -> Bool {
        FileManager.default.fileExists(atPath: AssetPath.url(src, assets: store.assetsURL).path)
    }
}
