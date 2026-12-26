import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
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

extension AudioAITests {
    private static func wav(_ samples: [Float]) throws -> Data {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("arclight-wav-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: u) }
        try AudioFiles.writeWAV(samples, sampleRate: 48000, to: u)
        return try Data(contentsOf: u)
    }

    static func wavData(seconds: Double = 0.5) throws -> Data {
        try wav(SoundSynth.render(.pop, duration: seconds))
    }

    static func silentWAV(seconds: Double = 0.5) throws -> Data {
        try wav([Float](repeating: 0, count: Int(48000 * seconds)))
    }

    static func shortWAV(seconds: Double = 0.05) throws -> Data {
        let n = max(1, Int(48000 * seconds))
        let samples = (0..<n).map { Float(sin(Double($0) * 0.1) * 0.5) }
        return try wav(samples)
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

    static func assetFiles(_ store: ProjectStore) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.assetsURL.path)) ?? []).sorted()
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

}
