import Foundation
import simd

extension SceneCritic {
    struct AABB3D {
        var min: SIMD3<Float>
        var max: SIMD3<Float>
        var center: SIMD3<Float> { (min + max) * 0.5 }
        var size: SIMD3<Float> { max - min }
    }

    static func checkSpace(
        _ scene: Scene, samples: [(Double, [EvalNode])], width W: Double, height H: Double, evaluator ev: Evaluator
    ) -> [SceneIssue] {
        var issues = checkForgotten3D(samples: samples)
        let cameras = samples.map { T, _ in
            (T, CameraState.make(ev.sceneValue(scene.camera, scene, T: T), width: Float(W), height: Float(H), time: T))
        }
        if let roomSample = firstRoom(in: samples) {
            issues += checkRoomCamera(
                room: roomSample.box, frontDisabled: roomSample.frontDisabled, cameras: cameras,
                duration: scene.duration)
            issues += checkRoomObjects(
                scene: scene, room: roomSample.box, nodes: roomSample.nodes, time: roomSample.time)
        }
        for (time, nodes) in samples {
            let stage = nodes.filter { $0.is3D && $0.opacity > 0.5 }
            guard stage.contains(where: { ["box", "model", "shape"].contains($0.node.type) }) else { continue }
            let contrast = check3DContrast(scene: scene, time: time, nodes: stage, evaluator: ev)
            if !contrast.isEmpty {
                issues += contrast
                break
            }
        }
        issues += checkCameraInsideSolid(samples: samples, cameras: cameras)
        issues += checkFrustumVisibility(samples: samples, cameras: cameras)
        return issues
    }

    private static func firstRoom(
        in samples: [(Double, [EvalNode])]
    ) -> (time: Double, box: AABB3D, frontDisabled: Bool, nodes: [EvalNode])? {
        for (T, nodes) in samples {
            if let rn = nodes.first(where: { $0.node.type == "box" && $0.bool("inside", false) }),
                let aabb = nodeAABB(rn)
            {
                let frontOff = rn.props["front"]?.bool == false
                return (T, aabb, frontOff, nodes)
            }
        }
        return nil
    }

    static func nodeAABB(_ n: EvalNode) -> AABB3D? {
        let hx: Float, hy0: Float, hy1: Float, hz: Float
        if n.node.type == "box" {
            let sz = n.props["size"]?.doubles ?? [400, 400, 400]
            guard sz.count >= 3 else { return nil }
            hx = Float(sz[0]) * 0.5
            let hy = Float(sz[1]) * 0.5
            hy0 = -hy; hy1 = hy
            hz = Float(sz[2]) * 0.5
        } else if n.node.type == "model" {
            let sz = Float(n.num("size", 400))
            hx = sz * 0.5; hz = sz * 0.5
            if n.str("pivot", "center") == "bottom" {
                hy0 = -sz; hy1 = 0
            } else {
                hy0 = -sz * 0.5; hy1 = sz * 0.5
            }
        } else {
            return nil
        }
        let corners = [
            SIMD3(-hx, hy0, -hz), SIMD3(hx, hy0, -hz), SIMD3(-hx, hy1, -hz), SIMD3(hx, hy1, -hz),
            SIMD3(-hx, hy0, hz), SIMD3(hx, hy0, hz), SIMD3(-hx, hy1, hz), SIMD3(hx, hy1, hz),
        ]
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for c in corners {
            let p = n.world * SIMD4(c, 1)
            let v = SIMD3(p.x, p.y, p.z)
            lo = simd_min(lo, v); hi = simd_max(hi, v)
        }
        return AABB3D(min: lo, max: hi)
    }

    private static func checkRoomCamera(
        room: AABB3D, frontDisabled: Bool, cameras: [(Double, CameraState)], duration: Double
    ) -> [SceneIssue] {
        var outsideAll = true
        var firstOutside: (Double, SIMD3<Float>)?
        for (T, cam) in cameras {
            let p = cam.position
            let inside =
                p.x >= room.min.x - 15 && p.x <= room.max.x + 15
                && p.y >= room.min.y - 15 && p.y <= room.max.y + 15
                && p.z >= room.min.z - 15 && p.z <= room.max.z + 15
            if inside {
                outsideAll = false
            } else if firstOutside == nil && !(frontDisabled && T >= 0.7 * duration) {
                firstOutside = (T, p)
            }
        }
        guard outsideAll || firstOutside != nil else { return [] }
        let hit = firstOutside ?? (cameras.first?.0 ?? 0, cameras.first?.1.position ?? .zero)
        let p = hit.1
        return [
            SceneIssue(
                severity: .error, category: .space, node: "camera", time: hit.0,
                message:
                    "camera at [\(Int(p.x)), \(Int(p.y)), \(Int(p.z))] is outside room bounds (x:\(Int(room.min.x))..\(Int(room.max.x)), y:\(Int(room.min.y))..\(Int(room.max.y)), z:\(Int(room.min.z))..\(Int(room.max.z)))"
            )
        ]
    }

    private static func checkRoomObjects(
        scene: Scene, room: AABB3D, nodes: [EvalNode], time T: Double
    ) -> [SceneIssue] {
        var issues: [SceneIssue] = []
        let objs: [(EvalNode, AABB3D)] = nodes.compactMap { n in
            guard (n.node.type == "box" && !n.bool("inside", false)) || n.node.type == "model",
                let b = nodeAABB(n)
            else { return nil }
            return (n, b)
        }
        let boxes = objs.filter { $0.0.node.type == "box" }
        let byId = Dictionary(scene.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        for (n, b) in objs {
            let c = b.center
            if c.x < room.min.x - 10 || c.x > room.max.x + 10 || b.max.y < room.min.y - 10 || b.min.y > room.max.y + 10
                || c.z < room.min.z - 10 || c.z > room.max.z + 10
            {
                issues.append(
                    SceneIssue(
                        severity: .error, category: .space, node: n.node.id, time: T,
                        message:
                            "center [\(Int(c.x)), \(Int(c.y)), \(Int(c.z))] is outside room (x:\(Int(room.min.x))..\(Int(room.max.x)), y:\(Int(room.min.y))..\(Int(room.max.y)), z:\(Int(room.min.z))..\(Int(room.max.z)))"
                    ))
                continue
            }
            if let floorIssue = checkVerticalSupport(n: n, box: b, room: room, boxes: boxes, byId: byId, time: T) {
                issues.append(floorIssue)
            }
        }
        issues += checkLightsInRoom(nodes: nodes, room: room, boxes: boxes, time: T)
        return issues
    }

    private static func checkVerticalSupport(
        n: EvalNode, box b: AABB3D, room: AABB3D, boxes: [(EvalNode, AABB3D)], byId: [String: Node], time T: Double
    ) -> SceneIssue? {
        let floorY = room.max.y
        if b.max.y > floorY + 15 {
            let over = b.max.y - floorY
            let curY = Float(n.props["y"]?.double ?? Double(n.world.columns.3.y))
            let fixY = Int((curY - over).rounded())
            return SceneIssue(
                severity: .error, category: .space, node: n.node.id, time: T,
                message: "sinks \(Int(over.rounded()))px below room floor y=\(Int(floorY)) — set y=\(fixY)")
        }
        guard b.max.y < floorY - 40 else { return nil }
        if isYAnimated(n.node, byId: byId) || b.min.y <= room.min.y + 40 { return nil }
        let supported = boxes.contains { otherNode, ob in
            guard otherNode.node.id != n.node.id else { return false }
            let xzOverlap =
                b.max.x >= ob.min.x - 10 && b.min.x <= ob.max.x + 10 && b.max.z >= ob.min.z - 10
                && b.min.z <= ob.max.z + 10
            guard xzOverlap else { return false }
            return abs(b.max.y - ob.min.y) <= 25
                || (b.max.y >= ob.min.y - 25 && b.max.y <= ob.min.y + 60 && ob.max.y > b.max.y)
        }
        guard !supported else { return nil }
        let gap = Int((floorY - b.max.y).rounded())
        let floorCenterY =
            n.node.type == "model" && n.str("pivot", "center") == "bottom"
            ? Int(floorY.rounded())
            : Int((floorY - b.size.y * 0.5).rounded())
        return SceneIssue(
            severity: .warning, category: .space, node: n.node.id, time: T,
            message:
                "floats \(gap)px above floor y=\(Int(floorY)) (not resting on any box) — set y=\(floorCenterY) or place on a surface"
        )
    }

    private static func isYAnimated(_ n: Node, byId: [String: Node]) -> Bool {
        var cur: Node? = n
        var hops = 0
        while let c = cur, hops < 16 {
            if c.props["y"]?.isAnimated == true { return true }
            cur = c.parent.flatMap { byId[$0] }
            hops += 1
        }
        return false
    }

    private static func checkLightsInRoom(
        nodes: [EvalNode], room: AABB3D, boxes: [(EvalNode, AABB3D)], time T: Double
    ) -> [SceneIssue] {
        var out: [SceneIssue] = []
        let floorY = room.max.y
        for n in nodes where n.node.type == "light" {
            let p = SIMD3(n.world.columns.3.x, n.world.columns.3.y, n.world.columns.3.z)
            if abs(p.y - floorY) <= 25 { continue }
            let onBox = boxes.contains { _, ob in
                p.x >= ob.min.x - 50 && p.x <= ob.max.x + 50 && p.z >= ob.min.z - 50 && p.z <= ob.max.z + 50
                    && abs(p.y - ob.min.y) <= 25
            }
            if !onBox {
                out.append(
                    SceneIssue(
                        severity: .warning, category: .space, node: n.node.id, time: T,
                        message:
                            "light pool at y=\(Int(p.y)) floats in mid-air — set y=\(Int(floorY)) (floor) or a table top y"
                    ))
            }
        }
        return out
    }

    private static func checkCameraInsideSolid(
        samples: [(Double, [EvalNode])], cameras: [(Double, CameraState)]
    ) -> [SceneIssue] {
        var warned = Set<String>()
        var out: [SceneIssue] = []
        for ((T, nodes), (_, cam)) in zip(samples, cameras) {
            let p = cam.position
            for n in nodes where n.node.type == "box" && !n.bool("inside", false) {
                guard !warned.contains(n.node.id), let b = nodeAABB(n) else { continue }
                if p.x > b.min.x + 2 && p.x < b.max.x - 2 && p.y > b.min.y + 2 && p.y < b.max.y - 2
                    && p.z > b.min.z + 2 && p.z < b.max.z - 2
                {
                    warned.insert(n.node.id)
                    out.append(
                        SceneIssue(
                            severity: .error, category: .space, node: n.node.id, time: T,
                            message: "camera is inside solid box '\(n.node.id)' — move camera outside or resize box"))
                }
            }
        }
        return out
    }

    private static func checkFrustumVisibility(
        samples: [(Double, [EvalNode])], cameras: [(Double, CameraState)]
    ) -> [SceneIssue] {
        var seen = Set<String>()
        var everPresent: [(String, Double)] = []
        for ((T, nodes), (_, cam)) in zip(samples, cameras) {
            for n in nodes where (n.node.type == "box" && !n.bool("inside", false)) || n.node.type == "model" {
                if !everPresent.contains(where: { $0.0 == n.node.id }) { everPresent.append((n.node.id, T)) }
                guard !seen.contains(n.node.id), let b = nodeAABB(n) else { continue }
                if isVisibleInCamera(b, cam: cam) { seen.insert(n.node.id) }
            }
        }
        return everPresent.filter { !seen.contains($0.0) }.map { id, T in
            SceneIssue(
                severity: .error, category: .space, node: id, time: T,
                message: "never visible in camera frame — check camera position/target or object x,y,z")
        }
    }

    private static func isVisibleInCamera(_ b: AABB3D, cam: CameraState) -> Bool {
        let corners = [
            SIMD3(b.min.x, b.min.y, b.min.z), SIMD3(b.max.x, b.min.y, b.min.z),
            SIMD3(b.min.x, b.max.y, b.min.z), SIMD3(b.max.x, b.max.y, b.min.z),
            SIMD3(b.min.x, b.min.y, b.max.z), SIMD3(b.max.x, b.min.y, b.max.z),
            SIMD3(b.min.x, b.max.y, b.max.z), SIMD3(b.max.x, b.max.y, b.max.z),
        ]
        var hasFront = false, hasBehind = false
        var loX: Float = .greatestFiniteMagnitude, hiX: Float = -.greatestFiniteMagnitude
        var loY: Float = .greatestFiniteMagnitude, hiY: Float = -.greatestFiniteMagnitude
        for c in corners {
            let clip = cam.viewProj * SIMD4(c, 1)
            if clip.w > 0.01 {
                hasFront = true
                let nx = clip.x / clip.w, ny = clip.y / clip.w
                loX = min(loX, nx); hiX = max(hiX, nx)
                loY = min(loY, ny); hiY = max(hiY, ny)
            } else {
                hasBehind = true
            }
        }
        guard hasFront else { return false }
        if hasBehind { return true }
        return hiX >= -1.08 && loX <= 1.08 && hiY >= -1.08 && loY <= 1.08
    }

    private static func checkForgotten3D(samples: [(Double, [EvalNode])]) -> [SceneIssue] {
        var warned = Set<String>()
        var out: [SceneIssue] = []
        for (T, nodes) in samples {
            for n in nodes where !n.is3D && ["text", "shape", "image", "symbol"].contains(n.node.type) {
                guard !warned.contains(n.node.id) else { continue }
                let has3DProp =
                    abs(n.num("z", 0)) > 0.5 || abs(n.num("rotationX", 0)) > 0.5 || abs(n.num("rotationY", 0)) > 0.5
                if has3DProp {
                    warned.insert(n.node.id)
                    out.append(
                        SceneIssue(
                            severity: .warning, category: .space, node: n.node.id, time: T,
                            message:
                                "sets z/rotationX/rotationY without \"3d\":true — 3D transform is ignored on 2D layers")
                    )
                }
            }
        }
        return out
    }

    private static func check3DContrast(
        scene: Scene, time: Double, nodes: [EvalNode], evaluator ev: Evaluator
    ) -> [SceneIssue] {
        var out: [SceneIssue] = []
        let boxes = nodes.filter { $0.node.type == "box" }
        func area(_ n: EvalNode) -> Float {
            let size = nodeAABB(n)?.size ?? .zero
            return size.x * size.y
        }
        let subjects = nodes.filter { ["box", "model", "shape"].contains($0.node.type) && $0.cardBlend == nil }
        let backdrop =
            boxes.first { $0.bool("inside", false) }
            ?? (subjects.count > 1 ? boxes.max { area($0) < area($1) } : nil)
        let heroes = subjects.filter { $0.node.id != backdrop?.node.id }
        let wall = backdrop?.bool("inside", false) == true ? "back" : "front"
        let face = backdrop?.props[wall]
        guard face?["src"] == nil, (backdrop?.faceEmission(wall) ?? 0) == 0 else { return [] }
        let base = RGBA.parse(face?["color"]) ?? backdrop?.color("color") ?? ev.background(scene, T: time)
        let backdropLum = luminance(base)
        let heroColors = heroes.compactMap { $0.color("color") ?? $0.color("fill") }
        if let brightest = heroColors.map(luminance).max(), backdropLum < 0.08, brightest < 0.09,
            !heroes.contains(where: \.hasEmission)
        {
            out.append(
                SceneIssue(
                    severity: .warning, category: .contrast, node: nil,
                    message:
                        "3D subjects are very dark against a dark backdrop — brighten hero colors for clear separation")
            )
        }
        if let post = ev.sceneValue(scene.post, scene, T: time)?.object,
            let grain = post["grain"]?.double, grain > 0.04, backdropLum < 0.08
        {
            out.append(
                SceneIssue(
                    severity: .warning, category: .contrast, node: nil,
                    message:
                        "post.grain \(Format.number(grain)) adds heavy noise on a dark 3D backdrop — keep grain <= 0.03"
                ))
        }
        return out
    }
}
