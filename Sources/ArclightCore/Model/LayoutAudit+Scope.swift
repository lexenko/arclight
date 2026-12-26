import CoreGraphics

extension LayoutAudit {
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

    /// Rules and ancestry are fixed for an export-grid scan. Resolve them
    /// once, leaving per-frame visibility and measured geometry to the evaluator.
    struct Scope {
        let required: Set<String>
        let continuousIDs: Set<String>
        private(set) var rules: [String: TypeRule] = [:]
        private(set) var additional = Set<String>()
        private var parents: [String: String] = [:]
        private(set) var pairs: [(String, String)] = []

        init(scene: Scene, options: Options) throws {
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
                pairs.append((pair[0], pair[1]))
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
            required = Set(separate.joined())
            if !required.isEmpty {
                let indices = try NodeHierarchy(scene.nodes).subtreeIndices(Array(required))
                additional = Set(indices.map { scene.nodes[$0].id })
                parents = scene.nodes.parentsByID.compactMapValues { $0 }
            }
        }

        /// A parent may appear after its children in the draw order. Only
        /// evaluated layers contribute to the separation tests.
        func includeParents(in boxes: inout [String: CGRect]) {
            for (id, rect) in boxes where additional.contains(id) {
                var current = id
                // Even malformed parent cycles cannot exceed this traversal budget.
                for _ in 0..<parents.count {
                    guard let parent = parents[current] else { break }
                    boxes[parent] = (boxes[parent] ?? .null).union(rect)
                    current = parent
                }
            }
        }
    }
}
