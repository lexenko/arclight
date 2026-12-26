import Foundation

extension LayoutAudit {
    /// Check authored endpoints, not every interpolated shade, antialiased pixel
    /// or color in supplied media. The project is the reference, even when a
    /// scene overrides a token with the same name.
    static func checkBrand(_ scene: Scene, project: Project, evaluator: Evaluator) -> [String] {
        let original = Evaluator(theme: project.theme)
        let tokens = project.theme.keys.map { original.resolve(.string("$" + $0)) }
        let colors = Set(tokens.compactMap { RGBA.parse($0)?.hex.prefix(7) })
        let fonts = Set(tokens.compactMap(\.string))
        var issues = Set<String>()

        func check(_ v: JSONValue, path: String, font: Bool = false, stop: Bool = false) {
            let value = evaluator.resolve(v)
            if font {
                if case .string(let name) = value, fonts.contains(name) {
                    if !TextLayout.fontExists(name) { issues.insert("\(path) missing font \(name)") }
                    return
                }
                issues.insert("\(path) font \(value.string ?? "?") outside the project theme")
            } else if !stop, let stops = value["stops"]?.array, !stops.isEmpty {
                for item in stops {
                    guard let pair = item.array, pair.count == 2 else {
                        issues.insert("\(path) invalid gradient stop")
                        continue
                    }
                    check(pair[1], path: path + " stop", stop: true)
                }
            } else if let c = RGBA.parse(value) {
                let rgb = c.hex.prefix(7)
                if c.a > 0 && !colors.contains(rgb) { issues.insert("\(path) \(rgb) outside the project palette") }
            } else {
                issues.insert("\(path) color unresolved")
            }
        }

        func inspect(_ prop: Prop, path: String, font: Bool = false) {
            switch prop {
            case .value(let v): check(v, path: path, font: font)
            case .keys(let keys):
                for key in keys { check(key.v, path: path, font: font) }
            case .expr: issues.insert("\(path) expression needs a rendered check")
            }
        }

        inspect(scene.background ?? .value("$bg"), path: "background")
        for node in scene.nodes where ["text", "shape", "symbol"].contains(node.type) {
            if node.type == "text" {
                inspect(node.props["font"] ?? .value("$display"), path: "\(node.id).font", font: true)
                if let runs = node.props["runs"] {
                    if let spans = runs.json.array {
                        for span in spans {
                            if let f = span["font"] { check(f, path: "\(node.id).runs", font: true) }
                            if let c = span["color"] { check(c, path: "\(node.id).runs") }
                        }
                    } else {
                        issues.insert("\(node.id).runs needs a rendered check")
                    }
                }
            }
            let paints = ["color", "fill", "stroke"].filter { node.props[$0] != nil }
            if paints.isEmpty { check("$fg", path: "\(node.id).default") }
            for name in paints {
                if let p = node.props[name] { inspect(p, path: "\(node.id).\(name)") }
            }
        }
        return issues.sorted()
    }
}
