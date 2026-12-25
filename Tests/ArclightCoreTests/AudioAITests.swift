import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

final class OpenverseMock: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var files: [String: Data] = [:]
    nonisolated(unsafe) static var requests: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let u = request.url!
        OpenverseMock.requests.append(u.path + (u.query.map { "?" + $0 } ?? ""))
        let body = OpenverseMock.files[u.path]
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: u, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class FakeAudio: AudioProvider, @unchecked Sendable {
    var requests: [AudioAI.Request] = []
    let wav: Data
    init(wav: Data) { self.wav = wav }
    func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio {
        requests.append(r)
        return GeneratedAudio(data: wav, model: AudioCatalog.models(r.kind)[0].id)
    }
}

final class ScriptedAudio: AudioProvider, @unchecked Sendable {
    var requests: [AudioAI.Request] = []
    let data: Data
    let model: String
    init(data: Data, model: String) { self.data = data; self.model = model }
    func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio {
        requests.append(r)
        return GeneratedAudio(data: data, model: model)
    }
}

final class ApprovalRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [AuthorizationPolicy.Request] = []

    @discardableResult
    func record(_ request: AuthorizationPolicy.Request) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        stored.append(request)
        return true
    }

    var requests: [AuthorizationPolicy.Request] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

final class AudioFalMock: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var submissions: [String] = []
    nonisolated(unsafe) static var reject: Set<String> = []
    nonisolated(unsafe) static var wav = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let absolute = url.absoluteString
        func reply(_ code: Int, _ body: Data, _ type: String = "application/json") {
            client?.urlProtocol(
                self,
                didReceive: HTTPURLResponse(
                    url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": type])!,
                cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
        if request.httpMethod == "POST" {
            let model = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            AudioFalMock.submissions.append(model)
            if AudioFalMock.reject.contains(model) {
                reply(422, Data(#"{"detail":[{"loc":["body","prompt"],"msg":"bad request"}]}"#.utf8))
            } else {
                reply(
                    200,
                    Data(
                        #"{"request_id":"a1","status_url":"https://queue.test/audio-status","response_url":"https://queue.test/audio-response"}"#
                            .utf8))
            }
        } else if url.host == "cdn.test" {
            reply(200, AudioFalMock.wav, "audio/wav")
        } else if absolute.hasSuffix("/audio-status") {
            reply(200, Data(#"{"status":"COMPLETED"}"#.utf8))
        } else if absolute.hasSuffix("/audio-response") {
            reply(200, Data(#"{"audio":{"url":"https://cdn.test/out.wav"}}"#.utf8))
        } else {
            reply(404, Data())
        }
    }
}

func offPool<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { c in
        Thread { c.resume(with: Result { try work() }) }.start()
    }
}

@Suite(.serialized) struct AudioAITests {
    static func wavData(seconds: Double = 0.5) throws -> Data {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("arclight-wav-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: u) }
        try AudioFiles.writeWAV(SoundSynth.render(.pop, duration: seconds), sampleRate: 48000, to: u)
        return try Data(contentsOf: u)
    }

    static func silentWAV(seconds: Double = 0.5) throws -> Data {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-silent-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: u) }
        try AudioFiles.writeWAV([Float](repeating: 0, count: Int(48000 * seconds)), sampleRate: 48000, to: u)
        return try Data(contentsOf: u)
    }

    static func shortWAV(seconds: Double = 0.05) throws -> Data {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("arclight-short-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: u) }
        let n = max(1, Int(48000 * seconds))
        let samples = (0..<n).map { Float(sin(Double($0) * 0.1) * 0.5) }
        try AudioFiles.writeWAV(samples, sampleRate: 48000, to: u)
        return try Data(contentsOf: u)
    }

    static func floatWAV(samples: [Float]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataSize = UInt32(samples.count * 4)
        d.append(Data("RIFF".utf8)); u32(36 + dataSize); d.append(Data("WAVEfmt ".utf8))
        u32(16); u16(3); u16(1); u32(48000); u32(48000 * 4); u16(4); u16(32)
        d.append(Data("data".utf8)); u32(dataSize)
        samples.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }

    static func falSession() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [AudioFalMock.self]
        return URLSession(configuration: c)
    }

    static func run(_ server: MCPServer, _ name: String, _ a: [String: JSONValue]) throws -> String {
        guard let tool = server.tools.first(where: { $0.name == name }) else { throw ToolError("no tool \(name)") }
        return try tool.run(a).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
    }

    @Test func soundOpsAddMergeAndRemoveClips() throws {
        var s = Scene(id: "s", duration: 4)
        s = try SceneOps.apply(
            [
                ["op": "sound", "src": "whoosh.wav", "offset": 2],
                ["op": "sound", "src": "whoosh.wav", "offset": 0.5, "gain": 0.7],
                ["op": "sound", "id": "pop", "src": "pop.wav", "offset": 1],
            ], to: s
        ).scene
        #expect(s.sounds?.map(\.id) == ["whoosh-2", "pop", "whoosh"])
        s = try SceneOps.apply([["op": "sound", "id": "pop", "gain": 0.5, "mute": true, "offset": .null]], to: s).scene
        let pop = try #require(s.sound("pop"))
        #expect(pop.gain == 0.5 && pop.mute == true && pop.offset == nil && pop.src == "pop.wav")
        #expect(s.audibleClips.map(\.id) == ["whoosh-2", "whoosh"])
        #expect(Outline.scene(s, project: Project(name: "p")).contains("  pop=pop.wav@0 (gain 0.5, muted)"))
        #expect(throws: (any Error).self) { try SceneOps.apply([["op": "sound", "id": "nope", "gain": 1]], to: s) }
        #expect(throws: (any Error).self) { try SceneOps.apply([["op": "sound", "id": "pop", "gain": 9]], to: s) }
        s = try SceneOps.apply([["op": "sound", "id": "pop", "remove": true]], to: s).scene
        #expect(s.sounds?.count == 2)
        s = try SceneOps.apply([["op": "scene", "sounds": .array([])]], to: s).scene
        #expect(s.sounds == nil)
        var withSound = s
        withSound.sounds = [
            {
                var r = AudioRef(src: "a.wav"); r.id = "a"; r.length = 0.4; return r
            }()
        ]
        let back = try JSONDecoder().decode(Scene.self, from: JSONEncoder().encode(withSound))
        #expect(back.sounds?.first?.length == 0.4)
        #expect(Schema.checkScene(back).isEmpty)
        var dup = back
        dup.sounds! += dup.sounds!
        #expect(Schema.checkScene(dup).contains("sounds: duplicate id 'a'"))
    }

    @Test func placementAndClipAgreeOnLengthAndFadeOut() {
        var a = AudioRef(src: "x.wav"); a.offset = 1; a.trim = 0.5; a.length = 1; a.fadeOut = 0.5
        let p = SceneAudio.placement(a, fileDuration: 4, sceneDuration: 5)
        #expect(p == .init(fileStart: 0.5, at: 1, length: 1))
        let c = AudioClip(a, fileDuration: 4, sceneDuration: 5)
        #expect(c.end == 2 && c.audibleEnd == 2)
        #expect(abs(c.envelope(at: 1.75) - 0.5) < 1e-9 && c.envelope(at: 1.2) == 1 && c.envelope(at: 2) == 0)
        var b = AudioRef(src: "x.wav"); b.offset = -1
        #expect(SceneAudio.placement(b, fileDuration: 4, sceneDuration: 2) == .init(fileStart: 1, at: 0, length: 2))
        b.offset = 3
        #expect(SceneAudio.placement(b, fileDuration: 4, sceneDuration: 3) == nil)
    }

    @Test func synthPresetsAreAudibleBoundedAndRepeatable() throws {
        for p in SoundSynth.Preset.allCases {
            let s = SoundSynth.render(p)
            #expect(s.count == Int(p.defaultDuration * SoundSynth.sampleRate), "\(p)")
            let peak = s.reduce(Float(0)) { max($0, abs($1)) }
            #expect(peak > 0.5 && peak <= 0.9, "\(p) peak \(peak)")
            #expect(s.allSatisfy { $0.isFinite }, "\(p)")
            #expect(abs(s.first!) < 0.01 && abs(s.last!) < 0.01, "\(p) starts and ends quietly")
        }
        #expect(SoundSynth.render(.whoosh, seed: 3) == SoundSynth.render(.whoosh, seed: 3))
        #expect(SoundSynth.render(.whoosh, seed: 3) != SoundSynth.render(.whoosh, seed: 4))
        let tp = try TempProject("synth")
        defer { tp.remove() }
        let name = try SoundSynth.write(.riser, duration: 1.5, pitch: 2, seed: 1, name: nil, store: tp.store)
        #expect(name == "riser.wav")
        let info = try #require(SceneAudio.info(tp.store.assetsURL.appendingPathComponent(name)))
        #expect(abs(info.duration - 1.5) < 0.01)
        #expect(
            try SoundSynth.write(.riser, duration: nil, pitch: 0, seed: 1, name: nil, store: tp.store) == "riser-2.wav")
    }

    @Test func audioFilesSniffAndRefuseWhatCantPlay() throws {
        #expect(AudioFiles.sniff(Data("RIFF\0\0\0\0WAVEfmt ".utf8)) == "wav")
        #expect(AudioFiles.sniff(Data("ID3\u{3}".utf8)) == "mp3")
        #expect(AudioFiles.sniff(Data([0xFF, 0xFB, 0x90, 0])) == "mp3")
        #expect(AudioFiles.sniff(Data("OggS\0".utf8)) == nil)
        let tp = try TempProject("sniff")
        defer { tp.remove() }
        #expect(throws: (any Error).self) { try AudioFiles.write(Data("OggS....".utf8), base: "x", store: tp.store) }
        #expect(try AudioFiles.write(try Self.wavData(), base: "pop", store: tp.store) == "pop.wav")
        let original = try Data(contentsOf: tp.store.assetsURL.appendingPathComponent("pop.wav"))
        #expect(throws: ImageAIError.self) {
            try AudioFiles.write(Data("RIFF\0\0\0\0WAVEfmt ".utf8), base: "pop", store: tp.store)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: tp.store.assetsURL.path) == ["pop.wav"])
        #expect(try Data(contentsOf: tp.store.assetsURL.appendingPathComponent("pop.wav")) == original)
        AudioFiles.credit(tp.store, asset: "pop.wav", line: "“Pop” by Someone, CC BY 4.0")
        AudioFiles.credit(tp.store, asset: "pop.wav", line: "“Pop” by Someone, CC BY 4.0")
        let credits = try String(contentsOf: tp.store.assetsURL.appendingPathComponent("CREDITS.md"), encoding: .utf8)
        #expect(credits.components(separatedBy: "pop.wav").count == 2)
    }

    @Test func analysisFindsTempoBeatsAndPhrases() {
        let sr = 22050.0
        var x = [Float](repeating: 0, count: Int(8 * sr))
        for b in 0..<16 {
            let at = Int((0.25 + Double(b) * 0.5) * sr)
            for i in 0..<400 where at + i < x.count { x[at + i] = Float(sin(Double(i) * 0.9) * exp(-Double(i) / 80)) }
        }
        let r = AudioAnalysis.analyze(samples: x, sampleRate: sr)
        #expect(r.bpm.map { abs($0 - 120) < 3 } == true, "bpm \(String(describing: r.bpm))")
        #expect(r.onsets.count >= 14 && r.onsets.count <= 17, "onsets \(r.onsets)")
        #expect(r.beats.contains { abs($0 - 2.25) < 0.04 }, "beats \(r.beats)")
        var v = [Float](repeating: 0, count: Int(4 * sr))
        for i in 0..<v.count {
            let t = Double(i) / sr
            if (0.2..<1.4).contains(t) || (2.1..<3.6).contains(t) { v[i] = Float(sin(t * 2 * .pi * 220) * 0.5) }
        }
        let p = AudioAnalysis.analyze(samples: v, sampleRate: sr)
        #expect(p.phrases.count == 2, "\(p.phrases)")
        #expect(
            abs((p.phrases.first?.lowerBound ?? 0) - 0.2) < 0.03 && abs((p.phrases.last?.upperBound ?? 0) - 3.6) < 0.03)
        #expect(p.bpm == nil)
        #expect(p.summary.contains("phrases between pauses (2)"))
    }

    @Test func speechVoiceListingAndPicking() {
        let vs = Speech.parse(
            "Albert              en_US    # Hello!\nMilena              ru_RU    # Привет!\nEddy (English (US)) en_US    # Hi\nSamantha            en_US    # Hi\n"
        )
        #expect(vs.map(\.name) == ["Albert", "Milena", "Eddy (English (US))", "Samantha"])
        #expect(Speech.pick(nil, text: "Привет, мир", from: vs)?.name == "Milena")
        #expect(Speech.pick(nil, text: "Hello world", from: vs)?.name == "Samantha")
        #expect(Speech.pick("eddy", text: "x", from: vs)?.name == "Eddy (English (US))")
    }

    @Test func falAudioRequestsFollowEachModel() {
        var r = AudioAI.Request(kind: .sfx, prompt: "door creak")
        r.duration = 40; r.loop = true
        let sfx = AudioCatalog.input(model: "elevenlabs/sound-effects/v3", r)
        #expect(sfx["text"] == "door creak" && sfx["duration_seconds"] == 30 && sfx["loop"] == true)
        #expect(AudioCatalog.input(model: "fal-ai/elevenlabs/sound-effects/v2", r)["duration_seconds"] == 22)
        var m = AudioAI.Request(kind: .music, prompt: "lofi")
        m.duration = 12
        #expect(AudioCatalog.input(model: "fal-ai/elevenlabs/music", m)["music_length_ms"] == 12000)
        #expect(AudioCatalog.input(model: "fal-ai/stable-audio-25/text-to-audio", m)["seconds_total"] == 12)
        var v = AudioAI.Request(kind: .voice, prompt: "Привет")
        v.voice = "Aria"; v.speed = 2; v.language = "ru"
        let tts = AudioCatalog.input(model: "fal-ai/elevenlabs/tts/multilingual-v2", v)
        #expect(tts["voice"] == "Aria" && tts["speed"] == 1.2 && tts["language_code"] == "ru")
        #expect(AudioCatalog.audioURL(in: ["audio": ["url": "https://x/a.mp3"]]) == "https://x/a.mp3")
        #expect(AudioCatalog.audioURL(in: ["audio": "https://x/b.wav"]) == "https://x/b.wav")
    }

    @Test func toolsSearchImportSynthGenerateAndAnalyze() async throws {
        try await offPool { try Self.toolsScenario() }
    }

    static func toolsScenario() throws {
        let tp = try TempProject("audio-mcp", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let wav = try Self.wavData()
        OpenverseMock.requests = []
        let item: JSONValue = [
            "id": "abc-123", "title": "Big Whoosh", "creator": "Kino", "duration": 800, "license": "by",
            "license_version": "4.0", "source": "freesound", "foreign_landing_url": "https://freesound.org/s/1",
            "url": "https://files.test/whoosh.wav", "filetype": "wav", "tags": [["name": "whoosh"]],
        ]
        let ogg: JSONValue = [
            "id": "ogg-1", "title": "Ogg only", "license": "cc0", "url": "https://files.test/a.ogg", "filetype": "ogg",
        ]
        let long: JSONValue = [
            "id": "long-1", "title": "Long", "license": "cc0", "duration": 90000, "url": "https://files.test/l.mp3",
            "filetype": "mp3",
        ]
        OpenverseMock.files = [
            "/v1/audio": try JSONEncoder().encode(JSONValue.object(["results": [ogg, long, item]])),
            "/v1/audio/abc-123": try JSONEncoder().encode(item),
            "/whoosh.wav": wav,
        ]
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [OpenverseMock.self]
        let server = MCPServer(projectPath: tp.url.path)
        server.soundLibraryOverride = SoundLibrary(
            session: URLSession(configuration: c), api: URL(string: "https://api.test/v1")!)
        let fake = FakeAudio(wav: wav)
        server.audioProviderOverride = fake

        let found = try run(
            server, "sound_search", ["query": "whoosh", "kind": "sfx", "max_seconds": 10, "source": "online"])
        #expect(found.contains("abc-123 — Big Whoosh") && found.contains("credit needed"))
        #expect(!found.contains("ogg-1") && !found.contains("long-1"))
        #expect(OpenverseMock.requests.first?.contains("source=freesound") == true)
        #expect(OpenverseMock.requests.first?.contains("license_type=commercial,modification") == true)

        let imported = try run(server, "sound_import", ["sound": "abc-123", "scene": "s", "at": 1.2, "gain": 0.7])
        #expect(imported.contains("asset big-whoosh.wav") && imported.contains("sound big-whoosh at 1.2s"))
        let credits = try String(contentsOf: tp.store.assetsURL.appendingPathComponent("CREDITS.md"), encoding: .utf8)
        #expect(credits.contains("big-whoosh.wav") && credits.contains("Kino"))

        _ = try run(server, "sound_synth", ["preset": "impact", "scene": "s", "at": 3, "id": "land"])
        _ = try run(server, "sound_generate", ["kind": "music", "prompt": "uplifting pop", "scene": "s"])
        #expect(fake.requests.last?.kind == .music && fake.requests.last?.duration == 6)
        try tp.store.reload()
        let s = try tp.store.scene("s")
        #expect(s.sounds?.map(\.id) == ["big-whoosh", "land"])
        #expect(s.sound("big-whoosh")?.gain == 0.7 && s.sound("land")?.offset == 3)
        #expect(s.audio?.src == "uplifting-pop.wav")

        let heard = try run(server, "audio_analyze", ["scene": "s", "sound": "land", "markers": "onsets"])
        #expect(heard.contains("times are scene times") && heard.contains("wrote"))
        try tp.store.reload()
        let marked = try tp.store.scene("s").markers ?? []
        #expect(marked.first?.name == "hit-1" && abs((marked.first?.t ?? 0) - 3) < 0.05)

        #expect(throws: (any Error).self) { try run(server, "sound_synth", ["preset": "kazoo"]) }
        #expect(throws: (any Error).self) { try run(server, "sound_import", ["sound": "../etc"]) }
    }

    @Test(.requiresMetal) func exportMixesSoundsWithTheAudio() async throws {
        try await offPool { try Self.exportScenario() }
    }

    static func exportScenario() throws {
        let tp = try TempProject("mix")
        defer { tp.remove() }
        let dir = tp.store.assetsURL
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try AudioFiles.writeWAV(
            SoundSynth.render(.impact, duration: 0.5), sampleRate: 48000, to: dir.appendingPathComponent("hit.wav"))
        var s = Scene(id: "s", duration: 1.5)
        s.nodes = [Node(id: "r", type: "shape", props: ["width": .value(40), "height": .value(40)])]
        var hit = AudioRef(src: "hit.wav"); hit.id = "hit"; hit.offset = 0.6
        s.sounds = [hit]
        let out = tp.url.appendingPathComponent("s.mp4")
        _ = try Exporter(renderer: try Renderer()).export(
            scene: s, project: Project(name: "p", size: [160, 90]), assets: dir, to: out, options: ExportOptions())
        let asset = AVURLAsset(url: out)
        let tracks = try blocking { try await asset.loadTracks(withMediaType: .audio).count }
        #expect(tracks == 1)
        s.sounds![0].offset = 5
        let silent = tp.url.appendingPathComponent("silent.mp4")
        _ = try Exporter(renderer: try Renderer()).export(
            scene: s, project: Project(name: "p", size: [160, 90]), assets: dir, to: silent, options: ExportOptions())
        let none = try blocking { try await AVURLAsset(url: silent).loadTracks(withMediaType: .audio).count }
        #expect(none == 0)
    }

    static func assetFiles(_ store: ProjectStore) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.assetsURL.path)) ?? []).sorted()
    }

    @Test func preflightRoutingAllowlistAndClamping() throws {
        var r = AudioAI.Request(kind: .sfx, prompt: "door")
        r.duration = 40
        let sfx = try AudioAI.preflight(r)
        #expect(sfx.model == "elevenlabs/sound-effects/v3")
        #expect(sfx.seconds == 30 && sfx.clampedFrom == 40)
        #expect(sfx.submissionsAtMost == 1 && sfx.fallbackChain.isEmpty)
        #expect(sfx.priceNote.contains("fal.ai"))
        #expect(sfx.purpose == .effect)
        r.duration = 0.1
        let short = try AudioAI.preflight(r)
        #expect(short.seconds == 0.5 && short.clampedFrom == 0.1)

        var music = AudioAI.Request(kind: .music, prompt: "score")
        music.purpose = .score
        music.duration = 12
        let score = try AudioAI.preflight(music)
        #expect(score.model == "fal-ai/elevenlabs/music" && score.seconds == 12)
        #expect(score.submissionsAtMost == 1 && score.fallbackChain.isEmpty)
        #expect(score.purpose == .score)
        music.duration = 900
        #expect(try AudioAI.preflight(music).seconds == 600)

        var ambience = AudioAI.Request(kind: .sfx, prompt: "rain")
        ambience.purpose = .ambience
        ambience.duration = 20
        let shortBed = try AudioAI.preflight(ambience)
        #expect(shortBed.model == "elevenlabs/sound-effects/v3" && shortBed.seconds == 20)
        ambience.duration = 45
        let longBed = try AudioAI.preflight(ambience)
        #expect(longBed.model == "fal-ai/stable-audio-25/text-to-audio" && longBed.seconds == 45)
        #expect(longBed.fallbackChain.isEmpty)

        var plain = AudioAI.Request(kind: .sfx, prompt: "door")
        plain.duration = 2
        plain.maxAttempts = 3
        let noFallback = try AudioAI.preflight(plain)
        #expect(noFallback.submissionsAtMost == 1 && noFallback.fallbackChain.isEmpty)
        plain.fallback = true
        plain.maxAttempts = 1
        let capped = try AudioAI.preflight(plain)
        #expect(capped.submissionsAtMost == 1 && capped.fallbackChain.isEmpty)
        plain.maxAttempts = 2
        let fallback = try AudioAI.preflight(plain)
        #expect(fallback.submissionsAtMost == 2)
        #expect(fallback.fallbackChain == ["fal-ai/elevenlabs/sound-effects/v2"])
        var fallbackScore = AudioAI.Request(kind: .music, prompt: "score")
        fallbackScore.duration = 12
        fallbackScore.fallback = true
        fallbackScore.maxAttempts = 2
        #expect(try AudioAI.preflight(fallbackScore).fallbackChain == ["fal-ai/stable-audio-25/text-to-audio"])
        fallbackScore.duration = 200
        #expect(try AudioAI.preflight(fallbackScore).fallbackChain.isEmpty)

        var unknown = AudioAI.Request(kind: .sfx, prompt: "mystery")
        unknown.model = "fal-ai/mystery/audio"
        #expect(throws: ImageAIError.self) { try AudioAI.preflight(unknown) }
        unknown.advancedModel = true
        let advanced = try AudioAI.preflight(unknown)
        #expect(advanced.model == "fal-ai/mystery/audio" && advanced.submissionsAtMost == 1)
    }

    @Test func falQueueMakesOneSubmissionUnlessFallbackOptedIn() async throws {
        AudioFalMock.submissions = []
        AudioFalMock.reject = ["elevenlabs/sound-effects/v3"]
        AudioFalMock.wav = try Self.wavData()
        var fal = FalProvider(
            key: "k",
            session: URLSession(
                configuration: {
                    let c = URLSessionConfiguration.ephemeral
                    c.protocolClasses = [AudioFalMock.self]
                    return c
                }()), base: URL(string: "https://queue.test")!)
        fal.poll = 0.01
        var r = AudioAI.Request(kind: .sfx, prompt: "door")
        r.duration = 1
        do {
            _ = try await fal.audio(r)
            Issue.record("expected the rejected primary model to throw")
        } catch {}
        #expect(AudioFalMock.submissions == ["elevenlabs/sound-effects/v3"])
        AudioFalMock.submissions = []
        r.fallback = true
        r.maxAttempts = 1
        do {
            _ = try await fal.audio(r)
            Issue.record("expected maxAttempts 1 to stop after the primary")
        } catch {}
        #expect(AudioFalMock.submissions == ["elevenlabs/sound-effects/v3"])
        AudioFalMock.submissions = []
        r.maxAttempts = 2
        let made = try await fal.audio(r)
        #expect(made.model == "fal-ai/elevenlabs/sound-effects/v2")
        #expect(AudioFalMock.submissions == ["elevenlabs/sound-effects/v3", "fal-ai/elevenlabs/sound-effects/v2"])
        #expect(made.failed.count == 1 && made.failed[0].contains("HTTP 422"))
    }

    @Test func validateRejectsSilentShortCorruptAndNonFinite() throws {
        #expect(AudioAI.validate(try Self.wavData()).status == .ok)
        let silent = AudioAI.validate(try Self.silentWAV())
        #expect(silent.status == .rejectedSilent)
        #expect((silent.momentaryMax ?? 0) <= -50 && (silent.peakDB ?? 0) <= -40)
        let short = AudioAI.validate(try Self.shortWAV())
        #expect(short.status == .rejectedInvalid && short.reason?.contains("too short") == true)
        let corrupt = AudioAI.validate(Data("not audio".utf8))
        #expect(corrupt.status == .rejectedInvalid)
        let nan = AudioAI.validate(Self.floatWAV(samples: [0, .nan, 0.5, 0]))
        #expect(nan.status == .rejectedInvalid)
        #expect(nan.reason?.contains("non-finite") == true)
        #expect(!AudioAI.validate(try Self.silentWAV()).isAccepted)
    }

    @Test func dryRunMakesNoNetworkOrApprovalCalls() throws {
        let tp = try TempProject("audio-dry", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        AudioFalMock.submissions = []
        AudioFalMock.reject = []
        AudioFalMock.wav = try Self.wavData()
        let server = MCPServer(projectPath: tp.url.path)
        let recorder = ApprovalRecorder()
        server.authorization = AuthorizationPolicy(approve: { recorder.record($0) })
        server.audioProviderOverride = FalProvider(
            key: "k", session: Self.falSession(), base: URL(string: "https://queue.test")!)
        let out = try Self.run(
            server, "sound_generate",
            [
                "kind": "music", "purpose": "score", "prompt": "sparse felt piano", "duration": 12,
                "scene": "s", "dryRun": true,
            ])
        #expect(out.contains("\"dryRun\":true"))
        #expect(out.contains("\"model\":\"fal-ai/elevenlabs/music\""))
        #expect(out.contains("\"normalizedSeconds\":12"))
        #expect(out.contains("\"submissionsAtMost\":1"))
        #expect(out.contains("\"fallbackChain\":[]"))
        #expect(out.contains("\"priceNote\":\"no list price in Arclight — see fal.ai pricing\""))
        #expect(out.contains("\"offlineFallback\":\"sound_phrase\""))
        #expect(out.contains("\"existingAsset\":null"))
        #expect(recorder.requests.isEmpty)
        #expect(AudioFalMock.submissions.isEmpty)
        #expect(AudioJobLedger.jobs(tp.store).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: AudioJobLedger.url(tp.store).path))
        #expect(Self.assetFiles(tp.store).isEmpty)
        let fallback = try Self.run(
            server, "sound_generate",
            [
                "kind": "music", "purpose": "score", "prompt": "sparse felt piano", "duration": 12,
                "scene": "s", "dryRun": true, "fallback": true,
            ])
        #expect(fallback.contains("\"submissionsAtMost\":2"))
        #expect(fallback.contains("\"fallbackChain\":[\"fal-ai/stable-audio-25/text-to-audio\"]"))
        #expect(recorder.requests.isEmpty && AudioFalMock.submissions.isEmpty)
        let clamped = try Self.run(
            server, "sound_generate",
            ["kind": "sfx", "purpose": "effect", "prompt": "thunder", "duration": 40, "dryRun": true])
        #expect(clamped.contains("\"normalizedSeconds\":30"))
        #expect(clamped.contains("\"clampedFrom\":40"))
    }

    @Test func unknownModelRejectedUnlessAdvancedModel() throws {
        let tp = try TempProject("audio-model", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let fake = FakeAudio(wav: try Self.wavData())
        server.audioProviderOverride = fake
        do {
            _ = try Self.run(
                server, "sound_generate",
                ["prompt": "mystery", "model": "fal-ai/unknown/audio"])
            Issue.record("expected a non-catalog model to be rejected")
        } catch {
            let text = "\(error)"
            #expect(text.contains("catalog") && text.contains("advancedModel"))
            #expect(text.contains("offlineFallback") && text.contains("sound_phrase"))
        }
        #expect(fake.requests.isEmpty)
        let dry = try Self.run(
            server, "sound_generate",
            [
                "prompt": "mystery", "model": "fal-ai/unknown/audio", "advancedModel": true, "dryRun": true,
            ])
        #expect(dry.contains("\"model\":\"fal-ai/unknown/audio\""))
        #expect(dry.contains("advancedModel"))
        #expect(fake.requests.isEmpty)
        _ = try Self.run(
            server, "sound_generate",
            ["prompt": "mystery", "model": "fal-ai/unknown/audio", "advancedModel": true])
        #expect(fake.requests.count == 1)
        #expect(fake.requests.last?.model == "fal-ai/unknown/audio")
        #expect(fake.requests.last?.advancedModel == true)
    }

    @Test func dedupeReusesExistingAssetUnlessForced() throws {
        let tp = try TempProject("audio-dedupe", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let fake = FakeAudio(wav: try Self.wavData())
        server.audioProviderOverride = fake
        let args: [String: JSONValue] = [
            "kind": "sfx", "prompt": "door creak", "duration": 1.5, "name": "creak",
        ]
        let first = try Self.run(server, "sound_generate", args)
        #expect(first.contains("asset creak.wav") && fake.requests.count == 1)
        #expect(Self.assetFiles(tp.store) == ["creak.wav"])
        let second = try Self.run(server, "sound_generate", args)
        #expect(second.contains("reused existing generation; no new charge"))
        #expect(fake.requests.count == 1)
        #expect(AudioJobLedger.jobs(tp.store).count == 1)
        #expect(Self.assetFiles(tp.store) == ["creak.wav"])
        var forced = args
        forced["force"] = true
        _ = try Self.run(server, "sound_generate", forced)
        #expect(fake.requests.count == 2)
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 2)
        #expect(jobs[0].requestHash?.count == 64 && jobs[0].requestHash == jobs[1].requestHash)
        #expect(jobs[0].status == "ok" && jobs[0].intent == "effect" && jobs[0].requestedSeconds == 1.5)
        #expect(jobs[0].asset == "creak.wav" && jobs[1].asset == "creak-2.wav")
        let raw = try String(contentsOf: AudioJobLedger.url(tp.store), encoding: .utf8)
        #expect(!raw.contains("door creak") && !raw.contains("prompt"))
    }

    @Test func musicWithoutDurationCannotBillOver30Seconds() throws {
        let tp = try TempProject("audio-music", scenes: [Scene(id: "long", duration: 60)])
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path)
        let fake = FakeAudio(wav: try Self.wavData())
        server.audioProviderOverride = fake
        let base: [String: JSONValue] = ["kind": "music", "prompt": "long score", "scene": "long"]
        do {
            _ = try Self.run(server, "sound_generate", base)
            Issue.record("expected an implicit 60s music request to be rejected")
        } catch {
            let text = "\(error)"
            #expect(text.contains("60") && text.contains("confirmSeconds"))
            #expect(text.contains("offlineFallback") && text.contains("sound_phrase"))
        }
        #expect(fake.requests.isEmpty && AudioJobLedger.jobs(tp.store).isEmpty)
        let dry = try Self.run(server, "sound_generate", base.merging(["dryRun": true]) { $1 })
        #expect(dry.contains("\"needsConfirmSeconds\":true"))
        #expect(dry.contains("60"))
        #expect(fake.requests.isEmpty)
        do {
            _ = try Self.run(server, "sound_generate", base.merging(["confirmSeconds": 30]) { $1 })
            Issue.record("expected confirmSeconds below the cue length to be rejected")
        } catch {
            #expect("\(error)".contains("confirmSeconds"))
        }
        #expect(fake.requests.isEmpty)
        _ = try Self.run(server, "sound_generate", base.merging(["confirmSeconds": 60]) { $1 })
        #expect(fake.requests.last?.duration == 60)
        _ = try Self.run(
            server, "sound_generate",
            ["kind": "music", "prompt": "short cue", "scene": "long", "duration": 12])
        #expect(fake.requests.last?.duration == 12)
        let jobs = AudioJobLedger.jobs(tp.store)
        #expect(jobs.count == 2 && jobs[0].requestedSeconds == 60 && jobs[0].intent == "score")
    }

    @Test func approvalDetailIncludesPurposeSecondsAndSubmissions() throws {
        let tp = try TempProject("audio-approval", scenes: [Scene(id: "s", duration: 6)])
        defer { tp.remove() }
        AudioFalMock.submissions = []
        AudioFalMock.reject = []
        AudioFalMock.wav = try Self.wavData()
        let server = MCPServer(projectPath: tp.url.path)
        let recorder = ApprovalRecorder()
        server.authorization = AuthorizationPolicy(approve: { recorder.record($0) })
        var fal = FalProvider(key: "k", session: Self.falSession(), base: URL(string: "https://queue.test")!)
        fal.poll = 0.01
        server.audioProviderOverride = fal
        _ = try Self.run(
            server, "sound_generate",
            ["kind": "music", "purpose": "score", "prompt": "felt piano", "duration": 12, "scene": "s"])
        #expect(recorder.requests.count == 1)
        let first = try #require(recorder.requests.first)
        #expect(first.capability == .paid && first.operation == "sound_generate")
        #expect(first.detail.contains("purpose score"))
        #expect(first.detail.contains("12s"))
        #expect(first.detail.contains("up to 1 paid submission"))
        #expect(first.detail.contains("no fallback"))
        #expect(first.detail.contains("ElevenLabs Music"))
        #expect(AudioFalMock.submissions == ["fal-ai/elevenlabs/music"])
        let recorder2 = ApprovalRecorder()
        server.authorization = AuthorizationPolicy(approve: { recorder2.record($0) })
        _ = try Self.run(
            server, "sound_generate",
            [
                "kind": "music", "purpose": "score", "prompt": "low strings", "duration": 12, "scene": "s",
                "fallback": true,
            ])
        #expect(recorder2.requests.count == 1)
        let second = try #require(recorder2.requests.first)
        #expect(second.detail.contains("up to 2 paid submission"))
        #expect(second.detail.contains("fal-ai/stable-audio-25/text-to-audio"))
    }
}
