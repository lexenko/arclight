import Foundation
import Metal
import simd

enum SurfacePass { case unlit, lit, studio, shadow }

// Per light, indexed exactly like LightsU. A zero slice marker means a regular point or spot.
// Coordinates are in world pixels. The projection doubles as the frame of the rectangular source.
struct ProjectorU {
    var rightSlope = SIMD4<Float>.zero
    var downSlice = SIMD4<Float>.zero
    var aperture = SIMD4<Float>.zero
    var driftScale = SIMD4<Float>.zero
    var depth = SIMD4<Float>.zero
}

struct Projector {
    let camera: CameraState
    let uniform: ProjectorU
    let lightIndex: Int
    let dust: Float

    init(source: WorldLight, lightIndex: Int, slice: Int, side: Int) {
        let settings = source.node.props["projector"]?.object ?? [:]
        func number(_ key: String, _ defaultValue: Float, _ upper: Float) -> Float {
            let value = settings[key]?.double.map(Float.init) ?? defaultValue
            return value.isFinite ? min(max(0, value), upper) : defaultValue
        }
        let range = source.range
        let width = number("width", range * 0.02, range * 2)
        let height = number("height", width, range * 2)
        let wind = settings["wind"]?.doubles ?? []
        let velocity = wind.count == 3 ? SIMD3(Float(wind[0]), Float(wind[1]), Float(wind[2])) : SIMD3(12, -7, 3)
        let eye = source.position
        let forward = source.aim.direction
        let roll = Float(source.node.num("rotation", 0)) * .pi / 180
        let cam = CameraState.perspective(
            eye: eye, forward: forward, roll: roll, near: range * 0.001, far: range,
            aspect: 1, height: Float(side), tangent: tan(source.outerAngle))
        dust = number("dust", 0, 1)
        self.lightIndex = lightIndex
        camera = cam
        let a = cam.far / (cam.far - cam.near)
        uniform = ProjectorU(
            rightSlope: SIMD4(cam.right, tan(source.outerAngle)),
            downSlice: SIMD4(-cam.up, Float(slice + 1)),
            aperture: SIMD4(width / 2, height / 2, number("shadow", 1, 1), number("haze", 0, 4)),
            driftScale: SIMD4(velocity * Float(source.node.t), 1 / max(1, number("scale", 180, 1e7))),
            depth: SIMD4(a, a * cam.near, number("turbulence", 0.4, 1), cam.near))
    }
}

/// The change in world-space ray direction per output pixel at unit view depth.
struct PixelRays {
    let right: SIMD3<Float>
    let down: SIMD3<Float>

    init(_ camera: CameraState, scale: Float) {
        let size = 1 / max(1e-6, camera.focalPx * scale)
        right = camera.right * size
        down = -camera.up * size
    }
}

struct FinishU {
    var worldToLocal = matrix_identity_float4x4
    var material = SIMD4<Float>.zero
    var grain = SIMD4<Float>.zero

    init(_ node: EvalNode) {
        guard let finish = node.props["finish"]?.object else { return }
        func amount(_ key: String, _ low: Double = 0) -> Float {
            Float(min(1, max(low, finish[key]?.double ?? 0)))
        }
        material = SIMD4(amount("metallic"), amount("coat"), amount("brush", -1), 1)
        // Invert only the layer transform. Texture scale is independent of source model units.
        if abs(node.world.determinant) > 1e-10 {
            worldToLocal = node.world.inverse
            grain = SIMD4(
                amount("grain"), 1 / Float(max(0.1, finish["scale"]?.double ?? 3)),
                finish["circular"]?.bool == true ? 1 : 0, Float(min(65504, max(0, finish["contact"]?.double ?? 0))))
        }
    }
}

// The renderer encodes one command stream. Reusing a single private array across subframes
// keeps the memory bound proportional to active projectors, independent of shutter samples.
final class StudioKit {
    let shapeShadow, texShadow, reliefShadow, boxShadow, meshShadow, skinShadow: MTLRenderPipelineState
    let box, mesh, skin, contact, scatter, resolve, motes: MTLRenderPipelineState
    private var maps: MTLTexture?
    private var noise: MTLTexture?

    init(
        depth: (String, String) throws -> MTLRenderPipelineState,
        surface: (String, String) throws -> MTLRenderPipelineState,
        contact: MTLRenderPipelineState, scatter: MTLRenderPipelineState, resolve: MTLRenderPipelineState,
        motes: MTLRenderPipelineState
    ) throws {
        shapeShadow = try depth("shape_vs", "shape_depth_fs")
        texShadow = try depth("tex_vs", "tex_depth_fs")
        reliefShadow = try depth("relief_vs", "tex_depth_fs")
        boxShadow = try depth("box_vs", "box_depth_fs")
        meshShadow = try depth("mesh_vs", "mesh_shadow_fs")
        skinShadow = try depth("mesh_skin_vs", "mesh_shadow_fs")
        box = try surface("box_vs", "studio_box_fs")
        mesh = try surface("mesh_vs", "studio_mesh_fs")
        skin = try surface("mesh_skin_vs", "studio_mesh_fs")
        self.contact = contact
        self.scatter = scatter
        self.resolve = resolve
        self.motes = motes
    }

    func shadowMaps(device: MTLDevice, side: Int, count: Int) -> MTLTexture? {
        // Finish-only draws still need a valid texture binding, but never sample it.
        let size = count > 0 ? side : 1
        if let maps, maps.width == size, maps.arrayLength >= count { return maps }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.depthFormat, width: size, height: size, mipmapped: false)
        desc.textureType = .type2DArray
        desc.arrayLength = max(1, count)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        maps = device.makeTexture(descriptor: desc)
        return maps
    }

    // A small tileable lattice. The shader filters it in object or world coordinates, never in
    // screen coordinates or frame order. Four independent channels also provide micro-normals.
    func lattice(device: MTLDevice) -> MTLTexture? {
        if let noise { return noise }
        let n = 64
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.width = n
        desc.height = n
        desc.depth = n
        desc.pixelFormat = .rgba8Unorm
        desc.storageMode = .shared
        desc.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        var data = [UInt32](repeating: 0, count: n * n * n)
        var seed: UInt32 = 0x3C6E_F372
        for i in data.indices {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            data[i] = seed
        }
        data.withUnsafeBytes {
            tex.replace(
                region: MTLRegionMake3D(0, 0, 0, n, n, n), mipmapLevel: 0, slice: 0,
                withBytes: $0.baseAddress!, bytesPerRow: 4 * n, bytesPerImage: 4 * n * n)
        }
        noise = tex
        return tex
    }
}
