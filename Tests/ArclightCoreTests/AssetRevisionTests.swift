import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized, .requiresMetal)
struct AssetRevisionTests {
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    private func install(_ data: Data, at url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: fixedDate], ofItemAtPath: url.path)
    }

    @Test func playbackNeverReusesACachedRevisionForACommitDecision() throws {
        let project = try TempProject("held-asset")
        defer { project.remove() }
        let url = project.store.assetsURL.appendingPathComponent("preview.dat")
        let held = FileStamp.hold
        FileStamp.hold = true
        defer { FileStamp.hold = held; FileStamp.reset() }
        try install(Data([1, 2]), at: url)
        let input = try #require(AssetRevision(url))
        let old = FileStamp.version(url.path)
        try install(Data([2, 1]), at: url)
        #expect(AssetRevision(url) != input)
        FileStamp.hold = false
        #expect(FileStamp.version(url.path) != old)
        try FileManager.default.removeItem(at: url)
        #expect(AssetRevision(url) == nil)
        #expect(FileStamp.of(url.path) == 0)
    }

    @Test func replacingAStillAtTheSameTimestampRefreshesTexturesAndBrowser() async throws {
        let image = Node(id: "subject", type: "image", props: ["src": .value("art.png")])
        let (doc, box) = try makeDoc(scene: Scene(id: "test", nodes: [image]))
        defer { box.remove() }
        let url = doc.assets.appendingPathComponent("art.png")
        try install(try #require(ImageData.png(FakeProvider().solid(32, 16, 1, 0, 0))), at: url)
        let first = await BrowserAssets.load(MediaSnapshot(doc))
        let renderer = doc.renderer
        for linear in [false, true] {
            let old = try #require(renderer.texture(src: "art.png", assets: doc.assets, linear: linear))
            #expect(old.width == 32)
        }
        let date = FileStamp.of(url.path)
        try install(try #require(ImageData.png(FakeProvider().solid(64, 16, 0, 1, 0))), at: url)
        #expect(FileStamp.of(url.path) == date)
        for linear in [false, true] {
            let new = try #require(renderer.texture(src: "art.png", assets: doc.assets, linear: linear))
            #expect(new.width == 64)
        }
        let second = await BrowserAssets.load(MediaSnapshot(doc))
        #expect(first.images.count == 1 && second.images.count == 1)
        #expect(first.images.first?.key != second.images.first?.key)
    }

    @Test func replacingAModelAtTheSameTimestampRefreshesTheMesh() throws {
        let project = try TempProject("mesh-change")
        defer { project.remove() }
        let assets = project.store.assetsURL
        let url = assets.appendingPathComponent("triangle.obj")
        let renderer = try Renderer()
        for width in [2, 5] {
            let mesh = "v 0 0 0\nv \(width) 0 0\nv 0 1 0\nf 1 2 3\n"
            try install(Data(mesh.utf8), at: url)
            let cached = try #require(renderer.gpuMesh(src: "triangle.obj", assets: assets))
            #expect(cached.extent == Float(width))
        }
    }

    @Test func reviewedEditRejectsInPlaceAudioChangesEvenIfTheTimestampWasRestored() throws {
        var scene = Scene(id: "review", duration: 2, nodes: [Node(id: "caption", type: "text")])
        scene.audio = AudioRef(src: "voice.wav")
        let (doc, box) = try makeDoc(scene: scene)
        defer { box.remove() }
        let url = doc.assets.appendingPathComponent("voice.wav")
        let audio = [Float](repeating: 0, count: 2400)
        try SceneMix.write(Stereo(l: audio, r: audio), to: url)
        try FileManager.default.setAttributes([.modificationDate: fixedDate], ofItemAtPath: url.path)
        doc.selection = "caption"
        doc.openMoment()
        doc.previewMoment("moveX", value: 12)
        let proposal = try #require(doc.moment.proposal)
        let before = doc.scene
        let writer = try FileHandle(forWritingTo: url)
        let end = try writer.seekToEnd()
        try writer.seek(toOffset: end - 2)
        try writer.write(contentsOf: Data([1, 0]))
        try writer.close()
        try FileManager.default.setAttributes([.modificationDate: fixedDate], ofItemAtPath: url.path)
        #expect(doc.momentAudioInputs() != proposal.request.audioInputs)
        doc.applyMoment()
        #expect(doc.scene == before)
        #expect(try ProjectStore(url: box.url).scene(scene.id) == before)
        #expect(doc.moment.error == MomentError.conflict.localizedDescription)
    }
}
