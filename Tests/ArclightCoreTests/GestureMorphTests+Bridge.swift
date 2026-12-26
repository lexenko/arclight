import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension GestureMorphTests {
    // MARK: - SoundBridge core

    @Test func cutPositionsFollowJoinedAndLegacyMath() throws {
        let scenes = [Scene(id: "a", duration: 1.1), Scene(id: "b", duration: 0.7), Scene(id: "c", duration: 1)]
        for fps in [30.0, 24.0, 23.976] {
            let cutB = try SoundBridge.cut(scenes: scenes, fps: fps, before: "b")
            let frames = Int((1.1 * fps).rounded(.up))
            #expect(cutB.prefixFrames == frames)
            #expect(cutB.sample == Int((Double(frames) / fps * Stereo.rate).rounded()))
            let cutC = try SoundBridge.cut(scenes: scenes, fps: fps, before: "c")
            let framesC = frames + Int((0.7 * fps).rounded(.up))
            #expect(cutC.sample == Int((Double(framesC) / fps * Stereo.rate).rounded()))
            let legacy = try SoundBridge.cut(scenes: scenes, fps: fps, before: "c", legacy: true)
            let legacyExpected =
                Int((Double(frames) / fps * Stereo.rate).rounded())
                + Int((Double(Int((0.7 * fps).rounded(.up))) / fps * Stereo.rate).rounded())
            #expect(legacy.sample == legacyExpected)
        }
        #expect(throws: (any Error).self) { try SoundBridge.cut(scenes: scenes, fps: 30, before: "a") }
        #expect(throws: (any Error).self) { try SoundBridge.cut(scenes: scenes, fps: 30, before: "missing") }
    }

    @Test func incomingContactAlignmentRejectsUnavailableHandles() throws {
        var clip = AudioRef(src: "x.wav")
        clip.id = "air"
        let cut = 48000
        // Aligned contact lands on cut − lead.
        let aligned = try SoundBridge.incoming(clip, leadMs: 320, contact: 0.25, fileDuration: 1.0, cutSample: cut)
        #expect(abs(aligned.placement.contact! - 0.68) < 1e-9)
        #expect(abs(aligned.placement.preRoll! - 0.25) < 1e-9)
        #expect(abs(aligned.placement.lead! - 0.32) < 1e-9)
        #expect(
            aligned.placement.offsetSample == Int((0.68 * Stereo.rate).rounded()) - Int((0.25 * Stereo.rate).rounded()))
        // Start alignment ignores any contact.
        let started = try SoundBridge.incoming(clip, leadMs: 320, contact: nil, fileDuration: 1.0, cutSample: cut)
        #expect(started.placement.offsetSample == cut - Int((0.32 * Stereo.rate).rounded()))
        #expect(started.placement.contact == nil && abs(started.placement.lead! - 0.32) < 1e-9)
        // Reverse, trim past contact, contact outside take and negative timeline offsets.
        var reverse = clip
        reverse.reverse = true
        #expect(throws: (any Error).self) {
            try SoundBridge.incoming(reverse, leadMs: 320, contact: 0.25, fileDuration: 1.0, cutSample: cut)
        }
        var trimmed = clip
        trimmed.trim = 0.3
        #expect(throws: (any Error).self) {
            try SoundBridge.incoming(trimmed, leadMs: 320, contact: 0.25, fileDuration: 1.0, cutSample: cut)
        }
        #expect(throws: (any Error).self) {
            try SoundBridge.incoming(clip, leadMs: 320, contact: 1.5, fileDuration: 1.0, cutSample: cut)
        }
        let early = try SoundBridge.incoming(clip, leadMs: 1200, contact: nil, fileDuration: 1.0, cutSample: 24000)
        #expect(early.placement.offsetSample == -33600)
        #expect(abs(early.placement.skipped - 0.7) < 1e-9)
        #expect(abs(early.placement.lead! - 0.5) < 1e-9)
    }

    @Test func outgoingCarryReportsTailTruncationAndShortfall() throws {
        var clip = AudioRef(src: "ring.wav")
        clip.id = "ring"
        clip.offset = 0.5
        let cut = 48000
        let normal = try SoundBridge.outgoing(clip, carryMs: 460, fileDuration: 2.0, cutSample: cut)
        #expect(normal.clip.length == 0.96)
        #expect(abs(normal.placement.end - 1.46) < 1e-9)
        #expect(abs(normal.placement.tail! - 0.46) < 1e-9)
        #expect(abs(normal.placement.truncation! - 1.04) < 1e-9)
        #expect(normal.placement.shortfall! < 1e-9)
        #expect(normal.placement.endSample == cut + Int((0.46 * Stereo.rate).rounded()))
        let short = try SoundBridge.outgoing(clip, carryMs: 460, fileDuration: 0.5, cutSample: cut)
        #expect(abs(short.placement.shortfall! - 0.46) < 1e-9)
        #expect(abs(short.placement.end - 1.0) < 1e-9)
        #expect(abs(short.placement.tail! - 0.0) < 1e-9)
        clip.offset = 1.5
        #expect(throws: (any Error).self) {
            try SoundBridge.outgoing(clip, carryMs: 460, fileDuration: 2.0, cutSample: cut)
        }
    }

    // MARK: - sound_bridge joined alignment and safe upsert

    private func writeImpulseAsset(_ store: ProjectStore, name: String, contact: Double) throws {
        let rate = Stereo.rate
        var s = Stereo(count: Int(rate))
        let at = Int((contact * rate).rounded())
        s.l[at] = 0.5
        s.r[at] = 0.5
        try SceneMix.write(s, to: store.assetsURL.appendingPathComponent(name))
    }

    private func writeSineAsset(_ store: ProjectStore, name: String, seconds: Double, hz: Double = 300) throws {
        let rate = Stereo.rate
        let count = Int(seconds * rate)
        var s = Stereo(count: count)
        for i in 0..<count {
            let v = Float(sin(2 * .pi * hz * Double(i) / rate) * 0.2)
            s.l[i] = v
            s.r[i] = v
        }
        try SceneMix.write(s, to: store.assetsURL.appendingPathComponent(name))
    }

    private func bridgeServer(_ project: TempProject, fps: Double) throws -> MCPServer {
        var p = project.store.project
        p.fps = fps
        try project.store.update(project: p)
        return MCPServer(projectPath: project.url.path, chat: true)
    }

    @Test(arguments: [30.0, 24.0, 23.976])
    func jCutContactLandsWithinOneSampleOnJoinedMix(fps: Double) throws {
        let project = try TempProject(
            "bridge-j", scenes: [Scene(id: "s1", duration: 1.0), Scene(id: "s2", duration: 1.5)])
        defer { project.remove() }
        let server = try bridgeServer(project, fps: fps)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        try writeImpulseAsset(project.store, name: "air.wav", contact: 0.25)
        let result = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 320, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        let jSummary = result.compactMap { $0["text"]?.string }.joined()
        #expect(jSummary.contains("soundtrack: 1 clips (1 added"))
        let store = try ProjectStore(url: project.url)
        let track = try #require(store.project.soundtrack?.first { $0.id == "air" })
        #expect(track.role == "sfx")
        let scenes = store.orderedScenes
        let counts = scenes.map { max(1, Int(($0.duration * fps).rounded(.up))) }
        let cut = Int((Double(counts[0]) / fps * Stereo.rate).rounded())
        let expectedContact = cut - Int((0.32 * Stereo.rate).rounded())
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: fps, project: store.project, assets: store.assetsURL))
        let hits = (0..<mix.count).filter { abs(mix.l[$0]) > 0.05 }
        #expect(hits.count == 1)
        let found = try #require(hits.first)
        #expect(abs(found - expectedContact) <= 1, "fps \(fps): impulse \(found) vs \(expectedContact)")
        #expect(abs(mix.l[found]) > 0.3 && abs(mix.r[found]) > 0.3)
        // Start alignment places the file start at cut − lead, so the impulse is 0.25s later.
        let startArgs: [String: JSONValue] = [
            "cut": "s2.in",
            "incoming": ["id": "air", "src": "air.wav", "leadMs": 320, "align": "start", "role": "sfx"],
        ]
        _ = try tool.run(startArgs)
        let startedStore = try ProjectStore(url: project.url)
        #expect(startedStore.project.soundtrack?.count == 1)
        let startedMix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: fps, project: startedStore.project, assets: startedStore.assetsURL)
        )
        let startedHits = (0..<startedMix.count).filter { abs(startedMix.l[$0]) > 0.05 }
        let startedFound = try #require(startedHits.first)
        let expectedStart = cut - Int((0.32 * Stereo.rate).rounded()) + Int((0.25 * Stereo.rate).rounded())
        #expect(abs(startedFound - expectedStart) <= 1)
    }

    @Test func lCutCarriesPastCutWithoutGlobalTail() throws {
        let project = try TempProject(
            "bridge-l", scenes: [Scene(id: "s1", duration: 1.0), Scene(id: "s2", duration: 0.7)])
        defer { project.remove() }
        let server = try bridgeServer(project, fps: 30)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        try writeSineAsset(project.store, name: "ring.wav", seconds: 2.0)
        let result = try tool.run([
            "cut": "s2.in",
            "outgoing": ["id": "ring", "src": "ring.wav", "at": 0.5, "carryMs": 460, "role": "sfx"],
        ])
        let summary = result.compactMap { $0["text"]?.string }.joined(separator: "\n")
        #expect(summary.contains("tail 0.46") && summary.contains("truncation"))
        let store = try ProjectStore(url: project.url)
        #expect(store.project.soundTail == nil, "single L-cut must not enable a global tail")
        let track = try #require(store.project.soundtrack?.first { $0.id == "ring" })
        let cut = Int((Double(30) / 30 * Stereo.rate).rounded())
        let endSample = cut + Int((0.46 * Stereo.rate).rounded())
        #expect(abs(track.offset! - 0.5) < 1e-9)
        #expect(abs((track.offset ?? 0) + (track.length ?? 0) - Double(endSample) / Stereo.rate) < 1e-9)
        let scenes = store.orderedScenes
        let counts = scenes.map { max(1, Int(($0.duration * 30).rounded(.up))) }
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: 30, project: store.project, assets: store.assetsURL))
        #expect(mix.count == Int((Double(counts.reduce(0, +)) / 30 * Stereo.rate).rounded()), "no tail extension")
        // Sound carries across the cut, ends exactly at the L-cut end, and stays silent after.
        #expect(abs(mix.l[cut - 100]) > 0.02 && abs(mix.l[cut + 100]) > 0.02)
        let last = (0..<min(endSample + 100, mix.count)).last { abs(mix.l[$0]) > 0.005 }
        let foundLast = try #require(last)
        #expect(abs(foundLast - (endSample - 1)) <= 1, "last sample \(foundLast) vs \(endSample - 1)")
        #expect(mix.l[endSample..<min(endSample + 200, mix.count)].allSatisfy { abs($0) < 0.0005 })
    }

    @Test func bridgeUpsertsByIDPreservingUnrelatedTracksAndReResolvesAfterEdits() throws {
        let project = try TempProject(
            "bridge-upsert", scenes: [Scene(id: "s1", duration: 1.0), Scene(id: "s2", duration: 1.5)])
        defer { project.remove() }
        var p = project.store.project
        var bed = AudioRef(src: "bed.wav")
        bed.id = "bed"
        bed.role = "music"
        bed.offset = 0
        bed.gain = 0.5
        var unnamed = AudioRef(src: "legacy.wav")
        unnamed.role = "ambience"
        p.soundtrack = [bed, unnamed]
        try project.store.update(project: p)
        let silent = Stereo(count: 48000)
        try SceneMix.write(silent, to: project.store.assetsURL.appendingPathComponent("bed.wav"))
        try SceneMix.write(silent, to: project.store.assetsURL.appendingPathComponent("legacy.wav"))
        try writeImpulseAsset(project.store, name: "air.wav", contact: 0.25)
        try writeSineAsset(project.store, name: "ring.wav", seconds: 2.0)
        let server = try bridgeServer(project, fps: 24)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        _ = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 320, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        var store = try ProjectStore(url: project.url)
        let ids = store.project.soundtrack?.compactMap(\.id)
        #expect(ids == ["bed", "air"])
        #expect(store.project.soundtrack?.first == bed, "unrelated bed untouched")
        #expect(store.project.soundtrack?.count == 3)
        #expect(
            store.project.soundtrack?.contains { $0.id == nil && $0.src == "legacy.wav" } == true,
            "unnamed track preserved")
        // Preview reports without saving.
        let beforePreview = store.project
        let previewText = try tool.run([
            "cut": "s2.in", "preview": true,
            "incoming": ["id": "preview", "src": "air.wav", "leadMs": 100, "role": "sfx"],
        ]).compactMap { $0["text"]?.string }.joined()
        #expect(previewText.contains("preview only"))
        #expect(try ProjectStore(url: project.url).project == beforePreview)
        // Add outgoing, then update incoming in place by ID.
        _ = try tool.run([
            "cut": "s2.in",
            "outgoing": ["id": "ring", "src": "ring.wav", "at": 0.6, "carryMs": 400, "role": "sfx"],
        ])
        store = try ProjectStore(url: project.url)
        #expect(store.project.soundtrack?.compactMap(\.id) == ["bed", "air", "ring"])
        let firstAir = try #require(store.project.soundtrack?.first { $0.id == "air" })
        let firstRing = try #require(store.project.soundtrack?.first { $0.id == "ring" })
        _ = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 120, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        store = try ProjectStore(url: project.url)
        #expect(store.project.soundtrack?.compactMap(\.id) == ["bed", "air", "ring"])
        let secondAir = try #require(store.project.soundtrack?.first { $0.id == "air" })
        #expect(secondAir.offset! > firstAir.offset!)
        #expect(store.project.soundtrack?.first == bed)
        #expect(store.project.soundtrack?.first { $0.id == "ring" } == firstRing)
        // Changing an earlier scene length moves the cut; re-running re-resolves alignment.
        let scenesBefore = store.orderedScenes
        let countsBefore = scenesBefore.map { max(1, Int(($0.duration * 24).rounded(.up))) }
        let cutBefore = Int((Double(countsBefore[0]) / 24 * Stereo.rate).rounded())
        var s1 = try store.scene("s1")
        s1.duration = 1.5
        _ = try store.save(scene: s1, summary: "longer scene")
        _ = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 120, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        store = try ProjectStore(url: project.url)
        #expect(store.project.soundtrack?.count == 4)
        #expect(store.project.soundtrack?.compactMap(\.id) == ["bed", "air", "ring"])
        let scenesAfter = store.orderedScenes
        let countsAfter = scenesAfter.map { max(1, Int(($0.duration * 24).rounded(.up))) }
        let cutAfter = Int((Double(countsAfter[0]) / 24 * Stereo.rate).rounded())
        #expect(cutAfter > cutBefore)
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenesAfter, counts: countsAfter, fps: 24, project: store.project, assets: store.assetsURL))
        let hits = (0..<mix.count).filter { abs(mix.l[$0]) > 0.3 }
        let resolved = hits.filter { abs($0 - (cutAfter - Int((0.12 * Stereo.rate).rounded()))) <= 2 }
        #expect(resolved.count == 1 && hits.count == 1, "incoming re-resolved to new cut")
    }

    @Test func bridgeRejectsDoublePlaybackUnlessPromoted() throws {
        var s1 = Scene(id: "s1", duration: 1.0)
        var air = AudioRef(src: "air.wav")
        air.id = "air"
        air.offset = 0.1
        air.role = "sfx"
        s1.sounds = [air]
        let project = try TempProject("bridge-promote", scenes: [s1, Scene(id: "s2", duration: 1.0)])
        defer { project.remove() }
        try writeImpulseAsset(project.store, name: "air.wav", contact: 0.25)
        let server = try bridgeServer(project, fps: 30)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        let args: [String: JSONValue] = [
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 200, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ]
        #expect(throws: ToolError.self) { try tool.run(args) }
        var promoted = args
        promoted["promote"] = true
        let text = try tool.run(promoted).compactMap { $0["text"]?.string }.joined()
        #expect(text.contains("promoted air from s1"))
        let store = try ProjectStore(url: project.url)
        #expect(try store.scene("s1").sound("air") == nil, "promoted clip removed from the scene")
        #expect(store.project.soundtrack?.contains { $0.id == "air" } == true)
        // No duplicated impulse: only the soundtrack clip plays it.
        let scenes = store.orderedScenes
        let counts = scenes.map { max(1, Int(($0.duration * 30).rounded(.up))) }
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: 30, project: store.project, assets: store.assetsURL))
        let hits = (0..<mix.count).filter { abs(mix.l[$0]) > 0.05 }
        #expect(hits.count == 1)
    }
}
