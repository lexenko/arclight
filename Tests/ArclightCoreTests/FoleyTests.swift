import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct FoleyTests {
    @Test func allTakesDecodeAndHaveProvenance() throws {
        let rows = Foley.recordings
        #expect(!rows.isEmpty && Set(rows.map(\.id)).count == rows.count)
        for row in rows {
            #expect(row.id.hasPrefix("foley-") && row.license == "CC0-1.0")
            #expect(row.url.hasPrefix("https://freesound.org/people/\(row.creator)/sounds/"))
            #expect(!row.original.isEmpty && !row.keywords.isEmpty)
            if let id = row.derivedFrom {
                let original = try #require(rows.first { $0.id == id })
                let details = try #require(row.processing)
                #expect(original.derivedFrom == nil && original.url == row.url && original.creator == row.creator)
                #expect(!details.isEmpty && SoundLibrary.localItem(row).credit.contains(details))
            }
            let file = try Stereo.read(row.asset)
            #expect(abs(file.duration - row.duration) < 0.002, "\(row.id)")
            let descriptors = AudioDescriptors.measure(file)
            if let hz = descriptors.tone { #expect((40...4000).contains(hz)) }
            #expect(descriptors.line.contains("LUFS"))
            #expect(file.peak > 0.03 && file.peak < 0.99, "\(row.id)")
            if let point = row.contact { #expect((0..<file.duration).contains(point)) }
        }
    }

    @Test func invalidFrequencyCannotBreakTheToolResponse() {
        for hz in [Double.nan, .infinity, -1, 0] { #expect(AudioDescriptors.note(hz) == "unknown") }
        #expect(AudioDescriptors.note(440) == "A4")
    }

    @Test func localSearchAndCuePlacement() async throws {
        let lib = SoundLibrary()
        let sand = try await lib.search("sand", source: .local)
        #expect(sand.contains { $0.id == "foley-sift" })
        let surf = try #require(try await lib.search("surf", source: .local).first)
        #expect(surf.events != nil && surf.line.contains("take notes"))
        let whoosh = try await lib.search("whoosh", source: .local)
        #expect(whoosh.contains { $0.id == "foley-air" })
        let hits = try await lib.search("paper turn", kind: .sfx, source: .local)
        let hit = try #require(hits.first)
        #expect(hit.contact != nil && hit.licenseName == "CC0")
        #expect(try await lib.measure(hit).duration > 0)
        #expect(try await lib.search("paper train", source: .local).isEmpty)
        #expect(try await lib.search("rain", kind: .music, source: .local).isEmpty)
        #expect(try await lib.search("rain", maxSeconds: 1, source: .local).isEmpty)
        #expect(throws: (any Error).self) { try SoundLibrary.recording("foley-../catalog") }
        try await offPool {
            let project = try TempProject("foley", scenes: [Scene(id: "s", duration: 4)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path)
            let tool = try #require(server.tools.first { $0.name == "sound_import" })
            _ = try tool.run(["sound": .string(hit.id), "scene": "s", "contact_at": 2, "level": -9, "id": "sync"])
            try project.store.reload()
            let scene = try project.store.scene("s")
            let sound = try #require(scene.sound("sync"))
            let point = try #require(hit.contact)
            #expect(abs((sound.offset ?? 0) + point - 2) < 0.001)
            #expect(scene.audio == nil)
            let credits = try String(
                contentsOf: project.store.assetsURL.appendingPathComponent("CREDITS.md"), encoding: .utf8)
            let landing = try #require(hit.landing)
            #expect(credits.contains(landing))
            let rendered = SceneMix.render(scene, assets: project.store.assetsURL)
            #expect(rendered.mix.peak > 0.01)
            let check = try #require(server.tools.first { $0.name == "mix_check" })
            let response = try check.run(["joined": true])
            #expect(response.first?["text"]?.string?.contains("Joined master 4.00s") == true)
            let twoScenes = try #require(
                try ProjectSound.exportMix(
                    scenes: [Scene(id: "quiet", duration: 1), scene], counts: [30, 120], fps: 30,
                    project: project.store.project, assets: project.store.assetsURL))
            #expect(twoScenes.duration == 5)
            #expect(twoScenes.l.prefix(48000).allSatisfy { $0 == 0 })
            #expect(Array(twoScenes.l.dropFirst(48000)) == SceneMix.master(rendered.mix).l)
            _ = try tool.run([
                "sound": "foley-catch", "scene": "s", "contact_at": 0.05,
                "trim": 0.04, "rate": 0.5, "id": "early",
            ])
            try project.store.reload()
            let early = try #require(project.store.scene("s").sound("early"))
            #expect(abs((early.offset ?? 0) + 0.24) < 0.001)
            #expect(throws: (any Error).self) {
                try tool.run(["sound": "foley-catch", "scene": "s", "contact_at": 1, "trim": 0.3])
            }
            #expect(throws: (any Error).self) {
                try tool.run(["sound": .string(hit.id), "scene": "s", "contact_at": 1, "at": 0])
            }
        }
    }
}

extension FoleyTests {
    @Test func levelTracksEditedExposureAndSkipsDiscardedLoudSections() async throws {
        try await offPool {
            let project = try TempProject("trim", scenes: [Scene(id: "s", duration: 2)])
            defer { project.remove() }
            let assets = project.store.assetsURL
            try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
            let rate = Int(Stereo.rate)
            var signal: [Float] = []
            for i in 0..<(rate * 3) {
                let level = i < rate || i > rate * 2 ? 0.7 : 0.07
                signal.append(Float(level * sin(Double(i) * 0.1)))
            }
            try AudioFiles.writeWAV(signal, sampleRate: Stereo.rate, to: assets.appendingPathComponent("dynamic.wav"))
            let server = MCPServer(projectPath: project.url.path)
            _ = try server.place(
                "dynamic.wav", ["scene": "s", "at": 1, "trim": 1, "fadeIn": 0.8, "level": -10],
                store: project.store, defaultAs: "sound")
            try project.store.reload()
            let scene = try project.store.scene("s")
            let report = MixReport.make(scene, rendered: SceneMix.render(scene, assets: assets))
            let actual = try #require(report.rows.first?.level)
            #expect(abs(actual - (-26)) < 0.3)
        }
    }

    @Test func exposureIncludesTailAndBackgroundIsCheckedAsASum() throws {
        var sample = Stereo(count: 21000)
        sample.l[20999] = 1
        #expect(Loudness.loudestMoment(sample).start == 1800)
        let voice = Stereo(l: [Float](repeating: 0.12, count: 48000), r: [Float](repeating: 0, count: 48000))
        var mix = voice
        mix.l = voice.l.map { $0 * 1.65 }
        let worst = SoundAudit.backgroundCompetition(mix: mix, voice: voice, speech: [0...1], from: nil, to: nil)
        #expect(try #require(worst).delta > -4)
        #expect(SoundAudit.backgroundCompetition(mix: mix, voice: voice, speech: [0...0.5], from: 0.6, to: 1) == nil)
        #expect(SoundAudit.backgroundCompetition(mix: voice, voice: voice, speech: [0...1], from: nil, to: nil) == nil)
    }

    @Test func inventoryBeforeFirstImportAndNoFalseRepeatAcrossScenes() async throws {
        try await offPool {
            let project = try TempProject("empty", scenes: [Scene(id: "s", duration: 3)])
            defer { project.remove() }
            let store = project.store
            if FileManager.default.fileExists(atPath: store.assetsURL.path) {
                try FileManager.default.removeItem(at: store.assetsURL)
            }
            let server = MCPServer(projectPath: project.url.path)
            let inventory = try #require(server.tools.first { $0.name == "asset_list" })
            let empty = try inventory.run([:])
            #expect(empty.first?["text"]?.string?.contains("0 asset(s)") == true)
            let insert = try #require(server.tools.first { $0.name == "sound_import" })
            _ = try insert.run(["scene": "s", "sound": "foley-switch", "contact_at": 0.4])
            try store.reload()
            var scene = try store.scene("s")
            var another = try #require(scene.sounds?.first)
            another.id = "again"
            another.offset = 1
            scene.sounds?.append(another)
            #expect(SoundAudit.crossScene([scene], assets: store.assetsURL).isEmpty)
            another.role = "music"
            scene.audio = another
            scene.sounds?[0].duck = 10
            #expect(SoundAudit.speechPhrases(scene, assets: store.assetsURL).isEmpty)
            #expect(SceneAudio.speech(scene, assets: store.assetsURL).isEmpty)
        }
    }

    @Test func emptyLocalQueryReturnsAll59() async throws {
        let lib = SoundLibrary()
        let all = try await lib.search("", source: .local)
        #expect(all.count == 59)
        #expect(try await lib.search("", limit: 100, source: .local).count == 59)
        #expect(Set(all.map(\.id)).count == 59)
        let previouslyHidden = [
            "foley-wind", "foley-detent", "foley-glide", "foley-tension", "foley-resolve", "foley-sift",
            "foley-crumble", "foley-flow", "foley-foam",
        ]
        for id in previouslyHidden { #expect(all.contains { $0.id == id }, "\(id)") }
        #expect(SoundLibrary.localItems.count == 59)
        let counts = SoundLibrary.familyCounts(all)
        #expect(counts.reduce(0) { $0 + $1.count } == 59)
        #expect(counts.contains { $0.family == "motion gestures" && $0.count == 5 })
        #expect(counts.contains { $0.family == "ambience" && $0.count == 6 })
        let server = MCPServer(projectPath: nil)
        let search = try #require(server.tools.first { $0.name == "sound_search" })
        let out = try search.run(["query": "", "source": "local"]).compactMap { $0.object?["text"]?.string }
            .joined(separator: "\n")
        for item in all { #expect(out.contains(item.id), "\(item.id)") }
        #expect(out.contains("Local summary: 59 item(s)"))
        #expect(out.contains("Gesture banks"))
        #expect(
            out.contains("keys") && out.contains("trace") && out.contains("sound_fit") && out.contains("audio_listen"))
        let capped = try search.run(["query": "", "source": "local", "limit": 100]).compactMap {
            $0.object?["text"]?.string
        }.joined(separator: "\n")
        #expect(capped.contains("foley-foam") && capped.contains("foley-wind"))
    }

    @Test func chalkQueryReturnsProxyNotFake() async throws {
        let lib = SoundLibrary()
        #expect(try await lib.search("chalk", source: .local).isEmpty)
        #expect(try await lib.search("slate", source: .local).isEmpty)
        let group = try #require(SoundLibrary.proxyGroups(for: "chalk").first)
        #expect(Set(group.proxies.map(\.id)).isSuperset(of: ["foley-pencil", "foley-stone", "foley-sift"]))
        #expect(group.proxies.allSatisfy { $0.note.contains("NOT chalk") })
        #expect(group.summary.contains("no chalk"))
        let server = MCPServer(projectPath: nil)
        let search = try #require(server.tools.first { $0.name == "sound_search" })
        let out = try search.run(["query": "chalk", "source": "local"]).compactMap { $0.object?["text"]?.string }
            .joined(separator: "\n")
        #expect(out.contains("no local match"))
        #expect(out.contains("foley-pencil") && out.contains("foley-stone") && out.contains("foley-sift"))
        #expect(out.contains("NOT chalk") && out.contains("honest proxy"))
        #expect(out.contains("sound_generate") && out.contains("dryRun"))
        #expect(!out.contains("foley-chalk"))
        let localIDs = Set(SoundLibrary.localItems.map(\.id))
        for q in ["breath", "resonant", "viscous", "clockwork", "loop", "drum", "bowl", "slate"] {
            let groups = SoundLibrary.proxyGroups(for: q)
            #expect(!groups.isEmpty, "\(q)")
            for g in groups {
                #expect(!g.proxies.isEmpty, "\(q)")
                for proxy in g.proxies { #expect(localIDs.contains(proxy.id), "\(proxy.id)") }
            }
        }
        let loopOut = try search.run(["query": "viscous loop", "source": "local"]).compactMap {
            $0.object?["text"]?.string
        }.joined(separator: "\n")
        #expect(loopOut.contains("no local match") && loopOut.contains("foley-flow") && loopOut.contains("foley-rain"))
    }

    @Test func gestureItemsListed() throws {
        let server = MCPServer(projectPath: nil)
        let search = try #require(server.tools.first { $0.name == "sound_search" })
        let motion = try search.run(["query": "motion", "source": "local"]).compactMap { $0.object?["text"]?.string }
            .joined(separator: "\n")
        let ids = motion.split(separator: "\n").compactMap { line -> String? in
            guard let first = line.split(separator: " ").first else { return nil }
            let id = String(first)
            return id.hasPrefix("motion-") || id.hasPrefix("foley-") ? id : nil
        }
        #expect(ids.count == 12)
        #expect(ids.filter { $0.hasPrefix("motion-") }.count == 5)
        #expect(
            motion.contains("Gesture banks") && motion.contains("keys") && motion.contains("trace")
                && motion.contains("sound_fit") && motion.contains("audio_listen"))
        let gesture = try search.run(["query": "gesture", "source": "local"]).compactMap { $0.object?["text"]?.string }
            .joined(separator: "\n")
        #expect(gesture.contains("no local match") && gesture.contains("sound_fit") && gesture.contains("audio_listen"))
        let keys = try search.run(["query": "keys", "source": "local"]).compactMap { $0.object?["text"]?.string }
            .joined(separator: "\n")
        #expect(
            keys.contains("no local match") && keys.contains("bundled gesture bank") && keys.contains("audio_listen"))
        let trace = try search.run(["query": "trace", "source": "local"]).compactMap { $0.object?["text"]?.string }
            .joined(separator: "\n")
        #expect(trace.contains("trace") && trace.contains("sound_fit"))
        let fit = try #require(server.tools.first { $0.name == "sound_fit" })
        #expect(fit.description.contains("two bundled gesture banks"))
        #expect(fit.description.contains("motion-*"))
        #expect(fit.description.contains("sound_import") && fit.description.contains("sound_phrase"))
    }
}
