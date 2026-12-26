import CoreGraphics
import Foundation
import simd

/// Export-grid preflight for short, editable 2D sequences. This is deliberately
/// separate from the sampled scene critic, which runs during ordinary edits.
package struct LayoutAudit {
    package struct Options: Decodable {
        package var insets: [Double]?
        package var allLayers: Bool?
        package var minSize: Double?
        package var brand: Bool?
        package var separate: [[String]]?
        package var continuous: [[String]]?
        package var typeRules: [TypeRule]?
        package var bars: BarScale?

        package init() {}
    }

    package struct TypeRule: Decodable {
        let ids: [String]
        let minSize: Double?
        let maxLines: Int?
        let sameSize: Bool?
    }

    package struct Finding {
        package let frame: Int
        package let detail: String
        fileprivate let severity: Double
    }

    package let frameCount: Int
    package let fps: Double
    package let area: CGRect
    package private(set) var findings = [String: Finding]()
    package private(set) var limits = Set<String>()
    package private(set) var bounds = [String: CGRect]()
    package private(set) var smallestType: Double?
    package private(set) var brand = [String]()
    package private(set) var checkedBarFrames = 0
    private let options: Options
    private var additional = Set<String>()
    private var measured = Set<String>()
    private var covered = Set<String>()
    private var continuousIDs = Set<String>()
    private var lastVisible = [Int: Int]()
    private var rules = [String: TypeRule]()
    private var sizes = [String: Double]()

    package var passed: Bool {
        !bounds.isEmpty && findings.isEmpty && limits.isEmpty && brand.isEmpty
    }

    package init(
        scene: Scene, project: Project, options: Options, assets: URL? = nil, expr: ExprEngine = ExprEngine()
    ) throws {
        let (w, h) = project.size(for: scene)
        let m = options.insets ?? [0, 0, 0, 0]
        guard m.count == 4, m.allSatisfy({ $0.isFinite && $0 >= 0 }),
            m[0] + m[2] < Double(w), m[1] + m[3] < Double(h)
        else { throw ModelError.invalid("insets need [left, top, right, bottom] pixels leaving a positive area") }
        if let floor = options.minSize, !floor.isFinite || floor < 0 {
            throw ModelError.invalid("minSize must be nonnegative")
        }
        self.options = options
        area = CGRect(x: m[0], y: m[1], width: Double(w) - m[0] - m[2], height: Double(h) - m[1] - m[3])
        fps = scene.fps ?? project.fps
        guard fps > 0, let count = Int(exactly: ceil(scene.duration * fps)), (1...7200).contains(count),
            scene.nodes.count <= 1_000_000 / count
        else {
            throw ModelError.invalid(
                "Layout scan exceeds 7,200 frames or one million layer frames. Check a shorter scene.")
        }
        frameCount = count
        let ids = Set(scene.nodes.map(\.id))
        guard ids.count == scene.nodes.count else { throw ModelError.invalid("Duplicate layer ids") }
        let separate = options.separate ?? [], continuous = options.continuous ?? []
        guard separate.count <= 128, continuous.count <= 128 else {
            throw ModelError.invalid("Limit separate and continuous to 128 groups each")
        }
        for pair in separate {
            guard pair.count == 2, pair[0] != pair[1], pair.allSatisfy(ids.contains) else {
                throw ModelError.invalid("separate expects pairs of distinct layer ids in this scene")
            }
        }
        let textIDs = Set(scene.nodes.filter { $0.type == "text" }.map(\.id))
        for group in continuous {
            guard (2...16).contains(group.count), Set(group).count == group.count,
                group.allSatisfy(textIDs.contains)
            else { throw ModelError.invalid("continuous expects groups of 2…16 distinct text ids") }
        }
        continuousIDs = Set(continuous.joined())
        for rule in options.typeRules ?? [] {
            guard !rule.ids.isEmpty, rule.ids.allSatisfy(textIDs.contains), (rule.minSize ?? 0) >= 0,
                (rule.maxLines ?? 1) > 0, rule.minSize != nil || rule.maxLines != nil || rule.sameSize == true
            else { throw ModelError.invalid("typeRules need text ids and minSize, maxLines or sameSize") }
            for id in rule.ids {
                guard rules[id] == nil else { throw ModelError.invalid("Repeated type rule for \(id)") }
                rules[id] = rule
            }
        }
        let required = Set(separate.joined())
        if !required.isEmpty {
            additional = required
            let children = Dictionary(grouping: scene.nodes, by: \.parent)
            var pending = Array(required)
            while let id = pending.popLast() {
                for child in children[id] ?? [] where additional.insert(child.id).inserted {
                    pending.append(child.id)
                }
            }
        }
        try options.bars?.validate(scene: scene, last: Double(count - 1) / fps)
        let evaluator = Evaluator(theme: scene.theme(over: project.theme), expr: expr)
        evaluator.variant = project.activeVariant
        evaluator.fps = fps
        if options.brand == true { brand = Self.checkBrand(scene, project: project, evaluator: evaluator) }
        var geometry = LayoutGeometry(assets: assets)
        for frame in 0..<count {
            if Task.isCancelled { throw CancellationError() }
            let time = Double(frame) / fps
            let nodes = evaluator.evaluate(scene, T: time)
            let boxes = try inspect(nodes, frame: frame, evaluator: evaluator, geometry: &geometry)
            if let scale = options.bars, time >= (scale.from ?? Double(count - 1) / fps) {
                checkBars(scale, nodes: nodes, boxes: boxes, frame: frame, evaluator: evaluator)
                checkedBarFrames += 1
            }
        }
        for id in required.subtracting(measured) { limits.insert("\(id) never measured for separation") }
        for id in continuousIDs.subtracting(covered) {
            record("\(id) continuity", 0, "never reaches 50% text opacity")
        }
        for id in rules.keys where bounds[id] == nil { limits.insert("\(id) has no visible type to measure") }
        if bounds.isEmpty { limits.insert("No visible layers in scope") }
    }

    mutating func record(_ key: String, _ frame: Int, _ detail: String, amount: Double = 1) {
        if let prior = findings[key], prior.severity >= amount { return }
        findings[key] = Finding(frame: frame, detail: detail, severity: amount)
    }

    private mutating func inspect(
        _ nodes: [EvalNode], frame: Int, evaluator: Evaluator, geometry: inout LayoutGeometry
    ) throws -> [String: CGRect] {
        let masks = Set(nodes.compactMap { $0.props["mask"]?["node"]?.string })
        let all = options.allLayers == true
        var boxes = [String: CGRect]()
        var readable = Set<String>()
        var lines: [(id: String, rect: CGRect)] = []
        for node in nodes where node.opacity > 0.0001 && !masks.contains(node.node.id) {
            let id = node.node.id
            let text = node.node.type == "text"
            if node.node.type == "group" {
                if node.props["mask"] != nil || node.props["effects"] != nil {
                    limits.insert("\(id) group compositing needs a rendered check")
                }
                continue
            }
            guard text || all || additional.contains(id) else { continue }
            if node.is3D || node.props["baseline"] != nil {
                limits.insert("\(id) needs a rendered check for projected or curved geometry")
                continue
            }
            if node.props["mask"] != nil || node.props["effects"] != nil {
                limits.insert("\(id) measured before masks and effects")
            }
            let box: CGRect
            if text {
                let ink = try geometry.ink(node, evaluator: evaluator)
                if let limit = ink.limit { limits.insert("\(id) \(limit)") }
                guard !ink.rows.isEmpty else { continue }
                if continuousIDs.contains(id), ink.rows.contains(where: { !$0.isEmpty }) {
                    if node.props["runs"] != nil { limits.insert("\(id) continuity needs plain text") }
                    let color = node.color("color") ?? node.color("fill") ?? RGBA.parse(evaluator.resolve("$fg"))
                    if node.opacity * (color?.a ?? 1) >= 0.5 {
                        readable.insert(id)
                    }
                }
                lines += ink.rows.map { (id, $0) }
                box = ink.rows.reduce(.null) { $0.union($1) }
                guard !box.isEmpty else { continue }
                smallestType = min(smallestType ?? ink.size, ink.size)
                let rule = rules[id]
                let floor = max(options.minSize ?? 0, rule?.minSize ?? 0)
                if ink.size + 0.001 < floor {
                    record(
                        "\(id) type", frame, "\(Self.px(ink.size))px below \(Self.px(floor))px",
                        amount: floor - ink.size)
                }
                if let allowed = rule?.maxLines, ink.lineCount > allowed {
                    record(
                        "\(id) wrap", frame, "\(ink.lineCount) lines, maximum \(allowed)", amount: Double(ink.lineCount)
                    )
                }
                if rule?.sameSize == true, let group = rule?.ids.first {
                    let size = node.num("size", 100)
                    let first = sizes[group] ?? size
                    sizes[group] = first
                    if abs(first - size) > 0.001 {
                        record(
                            "\(id) style", frame, "size \(Self.px(size))px differs from shared \(Self.px(first))px",
                            amount: abs(first - size))
                    }
                }
            } else if let rect = geometry.bounds(node, evaluator: evaluator) {
                box = rect
            } else {
                limits.insert("\(id) has no measurable 2D bounds")
                continue
            }
            guard !box.isEmpty, !box.isNull else { continue }
            guard [box.minX, box.minY, box.maxX, box.maxY].allSatisfy(\.isFinite) else {
                throw ModelError.invalid("\(id) has non-finite bounds at frame \(frame)")
            }
            boxes[id] = box
            guard all || text else { continue }
            bounds[id] = (bounds[id] ?? .null).union(box)
            for (edge, distance) in [
                ("left", area.minX - box.minX), ("top", area.minY - box.minY),
                ("right", box.maxX - area.maxX), ("bottom", box.maxY - area.maxY),
            ] where distance > 0.001 {
                record("\(id) \(edge)", frame, "\(Self.px(distance))px outside safe area", amount: distance)
            }
        }

        // Compare individual ink rows. Empty corners of multiline blocks are usable space.
        guard lines.count <= 512 else { throw ModelError.invalid("Too many simultaneous lines to check overlaps") }
        lines.sort { $0.rect.minY < $1.rect.minY }
        for (i, first) in lines.enumerated() {
            for second in lines[(i + 1)...] {
                if second.rect.minY >= first.rect.maxY { break }
                overlap(first.id, first.rect, second.id, second.rect, frame: frame)
            }
        }
        // Ignore lead-in and tail fades. Within the swap at least one state
        // needs half opacity, including any fading ancestor and paint alpha.
        if let groups = options.continuous {
            covered.formUnion(readable)
            for (i, group) in groups.enumerated() where !readable.isDisjoint(with: group) {
                if let last = lastVisible[i], last + 1 < frame {
                    let gap = frame - last - 1
                    record(
                        group.joined(separator: " / "), last + 1,
                        "all states below 50% opacity for \(gap) frames", amount: Double(gap))
                }
                lastVisible[i] = frame
            }
        }
        if let pairs = options.separate, !pairs.isEmpty {
            // Children follow parents even when the draw order puts a child first.
            let parents = Dictionary(uniqueKeysWithValues: nodes.map { ($0.node.id, $0.node.parent) })
            for (id, rect) in boxes where additional.contains(id) {
                var parent = parents[id] ?? nil
                while let p = parent {
                    boxes[p] = (boxes[p] ?? .null).union(rect)
                    parent = parents[p] ?? nil
                }
            }
            measured.formUnion(boxes.keys)
            for pair in pairs {
                if let a = boxes[pair[0]], let b = boxes[pair[1]] {
                    overlap(pair[0], a, pair[1], b, frame: frame)
                }
            }
        }
        return boxes
    }

    private mutating func overlap(_ a: String, _ r: CGRect, _ b: String, _ s: CGRect, frame: Int) {
        let intersection = r.intersection(s)
        guard !intersection.isNull, intersection.width > 0.001, intersection.height > 0.001 else { return }
        let pair = a == b ? "\(a) lines" : [a, b].sorted().joined(separator: " + ")
        record(
            pair, frame, "bounds overlap \(Self.px(intersection.width))×\(Self.px(intersection.height))px",
            amount: intersection.width * intersection.height)
    }

    static func px(_ v: Double) -> String { SafeNumber.describe((v * 100).rounded() / 100) }

    package var summary: String {
        let state = passed ? "clear" : "review"
        let kind = options.allLayers == true ? "2D bounds" : "text ink"
        var lines = ["Layout \(state) · \(kind) · \(bounds.count) layers · \(frameCount) frames at \(Self.px(fps)) fps"]
        if !bounds.isEmpty {
            let total = bounds.values.reduce(CGRect.null) { $0.union($1) }
            let spare = [
                total.minX - area.minX, total.minY - area.minY, area.maxX - total.maxX, area.maxY - total.maxY,
            ]
            lines.append(
                "Clearance inside safe area L/T/R/B in px: " + spare.map { Self.px($0) }.joined(separator: " / "))
        }
        if let smallestType { lines.append("Smallest effective type \(Self.px(smallestType))px") }
        if let bars = options.bars {
            lines.append("\(bars.rows.count) bars checked on \(checkedBarFrames) settled frames")
        }
        if let groups = options.continuous { lines.append("\(groups.count) text swaps checked at 50% opacity") }
        if options.brand == true {
            lines.append("Project palette and fonts · \(brand.count) exceptions in authored styles")
        }
        let issues =
            findings.keys.sorted().compactMap { key -> String? in
                guard let f = findings[key] else { return nil }
                return "\(key) · f\(f.frame) (\(Self.px(Double(f.frame) / fps))s) \(f.detail)"
            } + brand + limits.sorted()
        lines += issues.prefix(20)
        if issues.count > 20 { lines.append("… \(issues.count - 20) further findings") }
        lines.append("Geometry only. Inspect rendered contrast, occlusion and media content.")
        return lines.joined(separator: "\n")
    }
}
