import CoreGraphics
import Foundation

public enum ModelAI {
    public struct Result: Sendable {
        public var asset: String
        public var reference: String
        public var triangles: Int
    }

    static let objectStyle =
        "a single object, the whole of it in view, centred, on a plain light grey studio background, soft even light, no shadows, no text"

    public static func generate(
        prompt: String?, source: String?, name: String?, store: ProjectStore, provider: ImageProvider
    ) async throws -> Result {
        let base = ImageAI.slug(name ?? prompt ?? source.map(ImageAI.stem) ?? "model")
        let picture: CGImage
        let reference: String
        if let source {
            picture = try ImageData.load(AssetPath.url(source, assets: store.assetsURL))
            reference = source
        } else if let prompt, !prompt.trimmingCharacters(in: .whitespaces).isEmpty {
            picture = try await provider.generate(
                prompt: prompt + ", " + objectStyle, width: 1024, height: 1024, seed: nil)
            reference = try ImageAI.write(picture, base: base + "-ref", store: store)
            ImageAI.log(store, op: "generate", model: provider.name, prompt: prompt, source: nil, asset: reference)
        } else {
            throw ImageAIError.failed("model_generate needs a prompt or a source image")
        }
        let cutout = (try? LocalVisionProvider().removeBackground(image: picture)) ?? picture
        let glb = try await provider.model3D(image: cutout)
        let mesh: Mesh
        do { mesh = try GLB.parse(glb) } catch {
            throw ImageAIError.failed("the 3D model came back unreadable (\(error))")
        }
        let asset = try writeModel(glb, base: base, store: store)
        ImageAI.log(store, op: "model", model: provider.name, prompt: prompt, source: reference, asset: asset)
        return Result(asset: asset, reference: reference, triangles: mesh.triangleCount)
    }

    static func writeModel(_ data: Data, base: String, store: ProjectStore) throws -> String {
        try FileManager.default.createDirectory(at: store.assetsURL, withIntermediateDirectories: true)
        let name = Naming.freeFile(base, ext: "glb", in: store.assetsURL)
        try data.write(to: store.assetsURL.appendingPathComponent(name), options: .atomic)
        return name
    }

    public static func turntable(_ asset: String, project: Project) -> Scene {
        let (w, h) = project.size(for: Scene(id: "turntable", duration: 4))
        var s = Scene(id: "turntable", duration: 4)
        s.background = .value("#2a2a2e")
        s.nodes = [
            Node(
                id: "model", type: "model",
                props: [
                    "src": .value(.string(asset)), "x": .value(.number(Double(w) / 2)),
                    "y": .value(.number(Double(h) / 2)), "size": .value(.number(Double(min(w, h)) * 0.7)),
                    "material": .value("clay"), "color": .value("#d8d4cc"),
                    "rotationY": .keys([Keyframe(t: 0, v: 0), Keyframe(t: 4, v: 360)]),
                ])
        ]
        return s
    }
}
