import Foundation
import Testing

@testable import ArclightCore

struct SoundPrintTests {
    private func draft(_ scene: Scene, ids: [String]) throws -> Scene {
        try SceneOps.apply(ids.map { ["op": "sound", "id": .string($0), "src": "pending.wav"] }, to: scene).scene
    }

    private func parts(_ ids: [String]) -> [SoundPrint] {
        ids.enumerated().map { index, id in
            let samples = [Float](repeating: 0.08 * Float(index + 1), count: 2048)
            return SoundPrint(id: id, audio: Stereo(l: samples, r: samples))
        }
    }

    private func files(_ store: ProjectStore) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: store.assetsURL.path).sorted()
    }

    @Test func staleWriterLeavesTheWinnersRevisionAndExistingAssetsIntact() throws {
        let project = try TempProject("competing", scenes: [Scene(id: "s", duration: 2)])
        defer { project.remove() }
        let store = project.store
        let existing = store.assetsURL.appendingPathComponent("tap.wav")
        let original = Data("existing asset".utf8)
        try original.write(to: existing)
        let before = try store.scene("s")
        let ids = ["tap", "bed"]
        let pending = try draft(before, ids: ids)
        let other = try ProjectStore(url: project.url)
        var edit = before
        edit.duration = 3
        let winner = try other.save(scene: edit, expectedRev: before.rev)
        #expect(throws: ModelError.self) {
            try store.save(
                scene: pending, printing: parts(ids), expectedRev: before.rev, summary: "stale", source: .ai,
                validate: { _ in })
        }
        #expect(try files(store) == ["tap.wav"])
        #expect(try Data(contentsOf: existing) == original)
        try store.reload()
        #expect(try store.scene("s") == winner)
        #expect(store.history("s").map(\.rev) == [before.rev, winner.rev])
    }

    @Test func failedValidationRollsBackTheWholeGroupIncludingRenamedFiles() throws {
        let project = try TempProject("failed", scenes: [Scene(id: "s", duration: 2)])
        defer { project.remove() }
        let store = project.store
        let scene = try store.scene("s")
        let ids = ["tap", "bed"]
        let pending = try draft(scene, ids: ids)
        _ = try store.createAsset(Data([42]), name: "tap.wav")
        enum Rejected: Error { case invalid }
        #expect(throws: Rejected.self) {
            try store.save(
                scene: pending, printing: parts(ids), expectedRev: scene.rev, summary: "reject", source: .ai
            ) { resolved in
                #expect(resolved.sounds?.map(\.src) == ["tap-2.wav", "bed.wav"])
                throw Rejected.invalid
            }
        }
        #expect(try files(store) == ["tap.wav"])
        #expect(try ProjectStore(url: project.url).scene("s") == scene)
        #expect(store.history("s").map(\.rev) == [scene.rev])
    }

    @Test func partsInstallByIDInOneRevisionAndKeepBothOnNameCollision() throws {
        let project = try TempProject("printed", scenes: [Scene(id: "s", duration: 2)])
        defer { project.remove() }
        let store = project.store
        let scene = try store.scene("s")
        let ids = ["tap", "bed"]
        let pending = try draft(scene, ids: ids)
        let prints = parts(ids.reversed())
        let previous = try store.printSounds(prints)
        let saved = try store.save(
            scene: pending, printing: prints, expectedRev: scene.rev, summary: "both", source: .ai, validate: { _ in })
        #expect(previous == ["bed.wav", "tap.wav"])
        #expect(try files(store) == ["bed-2.wav", "bed.wav", "tap-2.wav", "tap.wav"])
        #expect(saved.sounds?.map(\.src) == ["tap-2.wav", "bed-2.wav"])
        #expect(saved.rev == scene.rev + 1)
        #expect(store.history("s").last?.summary == "both")
        #expect(store.snapshot("s", rev: saved.rev) == saved)
        for part in prints {
            let file = try #require(saved.sound(part.id)?.src)
            let decoded = try Stereo.read(store.assetsURL.appendingPathComponent(file))
            #expect(decoded.count == part.audio.count)
            #expect(abs(decoded.peak - part.audio.peak) < 0.00001)
        }
    }

    @Test func rollbackSkipsAFileReplacedOutsideTheProjectLock() throws {
        let project = try TempProject("external", scenes: [Scene(id: "s", duration: 2)])
        defer { project.remove() }
        let store = project.store
        let scene = try store.scene("s")
        let ids = ["tap", "bed"]
        let pending = try draft(scene, ids: ids)
        let external = Data("replacement".utf8)
        let tap = store.assetsURL.appendingPathComponent("tap.wav")
        enum Rejected: Error { case invalid }
        #expect(throws: Rejected.self) {
            try store.save(
                scene: pending, printing: parts(ids), expectedRev: scene.rev, summary: "reject", source: .ai
            ) { _ in
                try external.write(to: tap, options: .atomic)
                throw Rejected.invalid
            }
        }
        #expect(try files(store) == ["tap.wav"])
        #expect(try Data(contentsOf: tap) == external)
    }
}
