import Foundation
import simd

/// Geometry for one repeater or light at one camera sample, shared by the ground,
/// lighting, shadow and sprite passes. Motion blur prepares a fresh batch per sample.
struct InstanceBatch {
    let node: EvalNode
    let items: [[String: JSONValue]]
    let instances: [Instance]
    let world: [SIMD3<Float>]
    let depths: [Float]
    let ax, up, az, billboard: SIMD3<Float>
    let unitScale: Float
    let footprint: Footprint?

    var isLight: Bool { node.node.type == "light" }

    init?(_ node: EvalNode, camera: CameraState, evaluator: Evaluator, time: Double, duration: Double) {
        let isLight = node.node.type == "light"
        guard isLight || node.node.type == "repeater" else { return nil }
        var items = node.props["items"]?.array?.compactMap(\.object) ?? node.props["item"]?.object.map { [$0] } ?? []
        if items.isEmpty && !isLight { items = [["symbol": "basic/dot", "height": 40]] }
        let instances =
            isLight
            ? [Instance(pos: .zero, lit: 1)]
            : InstanceLayout.build(node, items: items, evaluator: evaluator, T: time, duration: duration)
        guard let first = instances.first else { return nil }
        self.node = node
        self.items = items
        self.instances = instances
        let matrix = node.world
        func direction(_ v: SIMD3<Float>) -> SIMD3<Float> {
            let r = matrix * SIMD4(v, 0)
            return SIMD3(r.x, r.y, r.z)
        }
        ax = direction(SIMD3(1, 0, 0))
        up = direction(SIMD3(0, -1, 0))
        az = direction(SIMD3(0, 0, 1))
        unitScale = simd_length(ax)
        let normal = simd_normalize(up)
        let right = camera.right - simd_dot(camera.right, normal) * normal
        billboard = simd_normalize(simd_length(right) < 1e-4 ? ax : right)
        world = instances.map { Self.point($0.pos, matrix) }
        depths = world.map { camera.depth($0) }
        if !isLight && (node.props["ground"] != nil || node.props["ambient"]?.object != nil) {
            footprint = Footprint(first: first.pos, rest: instances.dropFirst())
        } else {
            footprint = nil
        }
    }

    private static func point(_ local: SIMD3<Float>, _ matrix: simd_float4x4) -> SIMD3<Float> {
        let p = matrix * SIMD4(local, 1)
        return SIMD3(p.x, p.y, p.z)
    }

    func worldPoint(_ local: SIMD3<Float>) -> SIMD3<Float> { Self.point(local, node.world) }

    func visibleOrder(near: Float) -> [Int] {
        instances.indices.filter { depths[$0] > near && instances[$0].opacity > 0.001 }.sorted {
            depths[$0] > depths[$1]
        }
    }

    /// Local XZ bounds drive both the checker origin and the ambient wash.
    struct Footprint {
        let lower: SIMD2<Float>
        let size: SIMD2<Float>
        let center: SIMD3<Float>

        init(first: SIMD3<Float>, rest: ArraySlice<Instance>) {
            var low = SIMD2(first.x, first.z), high = low
            for instance in rest {
                let xz = SIMD2(instance.pos.x, instance.pos.z)
                low = simd_min(low, xz)
                high = simd_max(high, xz)
            }
            lower = low
            size = high - low
            center = SIMD3((high.x + low.x) / 2, 0, (high.y + low.y) / 2)
        }
    }
}

/// The shadow and object passes must use the same atlas, ordering and projected edges.
struct SpriteBatch {
    let batch: InstanceBatch
    let atlas: SpriteAtlas
    let order: [Int]
    private let facingCamera: Bool

    init(_ batch: InstanceBatch, atlas: SpriteAtlas, near: Float) {
        self.batch = batch
        self.atlas = atlas
        order = batch.visibleOrder(near: near)
        facingCamera = batch.node.str("facing", "camera") == "camera"
    }

    func edges(_ i: Int) -> (cell: SpriteAtlas.Cell, right: SIMD3<Float>, upV: SIMD3<Float>) {
        let inst = batch.instances[i]
        let cell = atlas.cell(for: inst)
        let h = cell.height * inst.scale
        var right = batch.billboard
        if !facingCamera {
            let yaw = inst.yaw * .pi / 180
            right = simd_normalize(batch.ax * cos(yaw) + batch.az * sin(yaw))
        }
        return (cell, right * h * cell.aspect * batch.unitScale, batch.up * h)
    }
}
