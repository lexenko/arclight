import AVFoundation
import Foundation
import Testing
import os

@testable import ArclightCore
@testable import ArclightMCP

final class AudioReviewMock: URLProtocol, @unchecked Sendable {
    struct Recorded {
        let method: String
        let url: URL
        let authorization: String?
        let body: Data
    }

    nonisolated(unsafe) static var requests: [Recorded] = []
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var payload = Data()

    static func reset() {
        requests = []
        status = 200
        payload = Data()
    }

    static func respond(_ json: String, status: Int = 200) {
        self.status = status
        payload = Data(json.utf8)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.requests.append(
            Recorded(
                method: request.httpMethod ?? "", url: request.url!,
                authorization: request.value(forHTTPHeaderField: "Authorization"), body: requestBody()))
        let response = HTTPURLResponse(
            url: request.url!, statusCode: Self.status, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.payload)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func requestBody() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: size)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

private func audioReviewMockSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [AudioReviewMock.self]
    return URLSession(configuration: configuration)
}

private func audioReviewConfig(model: String? = nil) throws -> AudioReviewConfig {
    try AudioReviewConfig.resolve(
        enabled: true, key: "sk-review-test", baseURL: "https://portal.test/compatible-mode/v1",
        model: model, session: audioReviewMockSession())
}

private func audioReviewOutput(_ values: [JSONValue]) -> String {
    values.compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
}

private func sourceWAV(
    seconds: Double = 3, amplitude: (Double) -> Double = { _ in 0.4 }
) throws -> Data {
    let rate = 48000.0
    let count = Int(seconds * rate)
    var samples = [Float](repeating: 0, count: count)
    for i in 0..<count {
        let t = Double(i) / rate
        samples[i] = Float(sin(2 * .pi * 440 * t) * amplitude(t))
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
        "arclight-review-source-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    try AudioFiles.writeWAV(samples, sampleRate: rate, to: url)
    return try Data(contentsOf: url)
}

private func wavFormat(_ wav: Data) -> (channels: Int, sampleRate: Int, bits: Int)? {
    guard let range = wav.range(of: Data("fmt ".utf8)), range.upperBound + 20 <= wav.count else { return nil }
    let offset = range.lowerBound
    func byte(_ i: Int) -> Int { Int(wav[i]) }
    let channels = byte(offset + 10) | byte(offset + 11) << 8
    let sampleRate = byte(offset + 12) | byte(offset + 13) << 8 | byte(offset + 14) << 16 | byte(offset + 15) << 24
    let bits = byte(offset + 22) | byte(offset + 23) << 8
    return (channels, sampleRate, bits)
}

private func inspectWAV(_ wav: Data) throws -> (info: SceneAudio.Info, peak: Float) {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
        "arclight-review-inspect-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    try wav.write(to: url)
    let info = try #require(SceneAudio.info(url))
    let stereo = try Stereo.read(url)
    return (info, stereo.peak)
}

private func makeAudioReviewProject(seconds: Double = 3) throws -> TempProject {
    let project = try TempProject("audio-review")
    try sourceWAV(seconds: seconds).write(to: project.store.assetsURL.appendingPathComponent("voice.wav"))
    return project
}

@Suite(.serialized) struct AudioReviewTests {
    @Test func uploadsBoundedIsolatedWAVWithConsentAndParsesReview() throws {
        let project = try makeAudioReviewProject()
        defer { project.remove() }
        let source = try sourceWAV(seconds: 3) { t in
            (0.9..<1.6).contains(t) ? 0.9 : 0.25
        }
        try source.write(to: project.store.assetsURL.appendingPathComponent("voice.wav"))
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return true
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(
            #"{"choices":[{"message":{"role":"assistant","content":"Steady low bed; no clipping. Reduce music 3 dB under speech."}}]}"#
        )
        let config = try audioReviewConfig()
        let result = try AudioReviewRuntime.withConfig(config) {
            try tool.run([
                "src": "voice.wav", "start": 0.1, "duration": 0.5, "intent": "check the mix bed",
            ])
        }
        let output = audioReviewOutput(result)
        #expect(output.contains("Steady low bed"))
        #expect(output.contains("qwen3.8-omni-flash"))
        #expect(AudioReviewMock.requests.count == 1)
        let request = try #require(AudioReviewMock.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://portal.test/compatible-mode/v1/chat/completions")
        #expect(request.authorization == "Bearer sk-review-test")
        let body = try JSONDecoder().decode(JSONValue.self, from: request.body)
        #expect(body["model"]?.string == "qwen3.8-omni-flash")
        #expect(body["modalities"]?.array?.compactMap(\.string) == ["text"])
        let messages = try #require(body["messages"]?.array)
        let content = try #require(messages.last?["content"]?.array)
        let textPart = try #require(content.first { $0["type"]?.string == "text" })
        #expect(textPart["text"]?.string?.contains("check the mix bed") == true)
        let audioPart = try #require(content.first { $0["type"]?.string == "input_audio" })
        #expect(audioPart["input_audio"]?["format"]?.string == "wav")
        let encoded = try #require(audioPart["input_audio"]?["data"]?.string)
        #expect(encoded.hasPrefix("data:audio/wav;base64,"))
        let wav = try #require(Data(base64Encoded: String(encoded.dropFirst("data:audio/wav;base64,".count))))
        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        let format = try #require(wavFormat(wav))
        #expect(format.channels == 1 && format.sampleRate == 16000 && format.bits == 16)
        let inspected = try inspectWAV(wav)
        #expect(abs(inspected.info.duration - 0.5) < 0.03)
        #expect(inspected.peak < 0.5)
        let auth = try #require(decisions.withLock { $0.first })
        #expect(auth.capability == .audioReview)
        #expect(auth.operation.contains("audio_review"))
        #expect(auth.project == project.url.lastPathComponent)
        #expect(auth.detail.contains("asset \"voice.wav\""))
        #expect(auth.detail.contains("0.1–0.6s"))
        #expect(auth.detail.contains("check the mix bed"))
        #expect(auth.detail.contains("qwen3.8-omni-flash"))
        #expect(auth.detail.contains("Alibaba Token Plan"))
        #expect(auth.detail.contains("https://portal.test/compatible-mode/v1/chat/completions"))
        #expect(auth.detail.contains("SHA-256"))
        #expect(auth.detail.contains("16000 Hz"))
        #expect(auth.detail.lowercased().contains("cost caveat"))
        #expect(auth.detail.lowercased().contains("quota"))
        #expect(!auth.detail.contains("sk-review-test"))
    }

    @Test func sceneMixUploadsBoundedWAVAndSelectableModel() throws {
        var scene = Scene(id: "s", duration: 2)
        scene.audio = AudioRef(src: "voice.wav")
        let project = try TempProject("audio-review-scene", scenes: [scene])
        defer { project.remove() }
        try sourceWAV(seconds: 3).write(to: project.store.assetsURL.appendingPathComponent("voice.wav"))
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return true
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(
            #"{"choices":[{"message":{"content":[{"type":"text","text":"Scene mix is balanced."}]}}]}"#
        )
        let config = try audioReviewConfig()
        let result = try AudioReviewRuntime.withConfig(config) {
            try tool.run([
                "scene": "s", "start": 0.5, "duration": 1, "model": "qwen-custom-omni",
            ])
        }
        #expect(audioReviewOutput(result).contains("Scene mix is balanced."))
        let request = try #require(AudioReviewMock.requests.first)
        let body = try JSONDecoder().decode(JSONValue.self, from: request.body)
        #expect(body["model"]?.string == "qwen-custom-omni")
        let messages = try #require(body["messages"]?.array)
        let content = try #require(messages.last?["content"]?.array)
        let audioPart = try #require(content.first { $0["type"]?.string == "input_audio" })
        let encoded = try #require(audioPart["input_audio"]?["data"]?.string)
        #expect(encoded.hasPrefix("data:audio/wav;base64,"))
        let wav = try #require(Data(base64Encoded: String(encoded.dropFirst("data:audio/wav;base64,".count))))
        let inspected = try inspectWAV(wav)
        #expect(inspected.info.channels == 1 && inspected.info.sampleRate == 16000)
        #expect(abs(inspected.info.duration - 1.0) < 0.03)
        let auth = try #require(decisions.withLock { $0.first })
        #expect(auth.capability == .audioReview)
        #expect(auth.detail.contains("scene \"s\" mix"))
        #expect(auth.detail.contains("qwen-custom-omni"))
        #expect(auth.detail.contains("Alibaba Token Plan"))
        #expect(auth.detail.contains("https://portal.test/compatible-mode/v1/chat/completions"))
    }

    @Test func durationIsBoundedToSourceEnd() throws {
        let project = try makeAudioReviewProject(seconds: 1)
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return true
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(#"{"choices":[{"message":{"content":"Fine."}}]}"#)
        let config = try audioReviewConfig()
        let result = try AudioReviewRuntime.withConfig(config) {
            try tool.run(["src": "voice.wav", "start": 0.25, "duration": 15])
        }
        #expect(audioReviewOutput(result).contains("bounded to the end of the source"))
        let request = try #require(AudioReviewMock.requests.first)
        let body = try JSONDecoder().decode(JSONValue.self, from: request.body)
        let messages = try #require(body["messages"]?.array)
        let content = try #require(messages.last?["content"]?.array)
        let audioPart = try #require(content.first { $0["type"]?.string == "input_audio" })
        let encoded = try #require(audioPart["input_audio"]?["data"]?.string)
        #expect(encoded.hasPrefix("data:audio/wav;base64,"))
        let wav = try #require(Data(base64Encoded: String(encoded.dropFirst("data:audio/wav;base64,".count))))
        let inspected = try inspectWAV(wav)
        #expect(abs(inspected.info.duration - 0.75) < 0.03)
        let auth = try #require(decisions.withLock { $0.first })
        #expect(auth.detail.contains("bounded to the end of the source"))
    }

    @Test func consentIsRequiredForEveryUpload() throws {
        let project = try makeAudioReviewProject()
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock {
                $0.append(request); return $0.count
            } == 1
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(#"{"choices":[{"message":{"content":"ok"}}]}"#)
        let config = try audioReviewConfig()
        let args: [String: JSONValue] = ["src": "voice.wav", "start": 0, "duration": 0.5]
        let first = try AudioReviewRuntime.withConfig(config) { try tool.run(args) }
        #expect(audioReviewOutput(first).contains("ok"))
        #expect(AudioReviewMock.requests.count == 1)
        #expect(throws: ToolError.self) {
            _ = try AudioReviewRuntime.withConfig(config) { try tool.run(args) }
        }
        #expect(AudioReviewMock.requests.count == 1)
        let all = decisions.withLock { $0 }
        #expect(all.count == 2)
        #expect(all.allSatisfy { $0.capability == .audioReview })
    }

    @Test func consentRejectionUploadsNothing() throws {
        let project = try makeAudioReviewProject()
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return false
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(#"{"choices":[{"message":{"content":"ok"}}]}"#)
        let config = try audioReviewConfig()
        #expect(throws: ToolError.self) {
            _ = try AudioReviewRuntime.withConfig(config) {
                try tool.run(["src": "voice.wav", "start": 0, "duration": 0.5])
            }
        }
        #expect(AudioReviewMock.requests.isEmpty)
        let auth = try #require(decisions.withLock { $0.first })
        #expect(auth.capability == .audioReview)
        #expect(auth.detail.contains("SHA-256"))
        #expect(auth.detail.contains("Alibaba Token Plan"))
    }

    @Test func missingConfigurationFailsClosed() throws {
        let session = audioReviewMockSession()
        #expect(throws: ToolError.self) {
            _ = try AudioReviewConfig.resolve(
                enabled: false, key: "k", baseURL: nil, model: nil, session: session)
        }
        #expect(throws: ToolError.self) {
            _ = try AudioReviewConfig.resolve(
                enabled: true, key: nil, baseURL: nil, model: nil, session: session)
        }
        #expect(throws: ToolError.self) {
            _ = try AudioReviewConfig.resolve(
                enabled: true, key: "   ", baseURL: nil, model: nil, session: session)
        }
        let defaultConfig = try AudioReviewConfig.resolve(
            enabled: true, key: "k", baseURL: nil, model: nil, session: session)
        #expect(
            defaultConfig.endpoint.absoluteString
                == "https://token-plan.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1/chat/completions")
        #expect(defaultConfig.model == "qwen3.8-omni-flash")
        let compatible = try AudioReviewConfig.resolve(
            enabled: true, key: "k", baseURL: "https://portal.test/compatible-mode/v1/",
            model: "qwen-custom-omni", session: session)
        #expect(compatible.endpoint.absoluteString == "https://portal.test/compatible-mode/v1/chat/completions")
        #expect(compatible.model == "qwen-custom-omni")
        for bad in [
            "http://evil.test/compatible-mode/v1",
            "https://user:pw@evil.test/compatible-mode/v1",
            "https://evil.test/services/aigc/multimodal-generation/generation",
            "https://evil.test/v1?x=1",
        ] {
            #expect(throws: ToolError.self) {
                _ = try AudioReviewConfig.resolve(
                    enabled: true, key: "k", baseURL: bad, model: nil, session: session)
            }
        }

        let project = try makeAudioReviewProject()
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return true
        }
        AudioReviewMock.reset()
        #expect(throws: ToolError.self) {
            _ = try AudioReviewRuntime.withConfigFailure("audio_review is off") {
                try tool.run(["src": "voice.wav", "start": 0, "duration": 0.5])
            }
        }
        #expect(AudioReviewMock.requests.isEmpty)
        #expect(decisions.withLock { $0.isEmpty })
    }

    @Test func inputIsolationAndBoundsFailClosed() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-review-outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let outside = parent.appendingPathComponent("outside.wav")
        try sourceWAV(seconds: 1).write(to: outside)

        let project = try makeAudioReviewProject()
        defer { project.remove() }
        let symlink = project.store.assetsURL.appendingPathComponent("link.wav")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outside)
        try Data("not audio".utf8).write(to: project.store.assetsURL.appendingPathComponent("notes.txt"))
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return true
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(#"{"choices":[{"message":{"content":"ok"}}]}"#)
        let config = try audioReviewConfig()
        let badArgs: [[String: JSONValue]] = [
            ["scene": "s", "src": "voice.wav", "start": 0, "duration": 0.5],
            ["scene": 5, "src": "voice.wav", "start": 0, "duration": 0.5],
            ["src": "voice.wav", "start": 0, "duration": 0.5, "model": false],
            ["start": 0, "duration": 0.5],
            ["src": "", "start": 0, "duration": 0.5],
            ["src": .string(outside.path), "start": 0, "duration": 0.5],
            ["src": "https://example.com/a.wav", "start": 0, "duration": 0.5],
            ["src": "../outside.wav", "start": 0, "duration": 0.5],
            ["src": "link.wav", "start": 0, "duration": 0.5],
            ["src": "notes.txt", "start": 0, "duration": 0.5],
            ["src": "missing.wav", "start": 0, "duration": 0.5],
            ["src": "voice.wav", "duration": 0.5],
            ["src": "voice.wav", "start": 0],
            ["src": "voice.wav", "start": -0.1, "duration": 0.5],
            ["src": "voice.wav", "start": 0, "duration": 0],
            ["src": "voice.wav", "start": 0, "duration": 15.1],
            ["src": "voice.wav", "start": false, "duration": 0.5],
            ["src": "voice.wav", "start": 0, "duration": "0.5"],
            ["src": "voice.wav", "start": 5, "duration": 0.5],
            ["src": "voice.wav", "start": 0, "duration": 0.5, "model": "bad model/../"],
        ]
        for args in badArgs {
            #expect(throws: ToolError.self) {
                _ = try AudioReviewRuntime.withConfig(config) { try tool.run(args) }
            }
        }
        #expect(AudioReviewMock.requests.isEmpty)
        #expect(decisions.withLock { $0.isEmpty })
    }

    @Test func sceneMixRejectsAudioOutsideAssets() throws {
        var relative = Scene(id: "relative", duration: 1)
        relative.audio = AudioRef(src: "../outside.wav")
        var urlScene = Scene(id: "url", duration: 1)
        var ref = AudioRef(src: "https://evil.test/a.wav")
        ref.id = "evil"
        urlScene.sounds = [ref]
        let project = try TempProject("audio-review-scene-escape", scenes: [relative, urlScene])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return true
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(#"{"choices":[{"message":{"content":"ok"}}]}"#)
        let config = try audioReviewConfig()
        for scene in ["relative", "url"] {
            #expect(throws: ToolError.self) {
                _ = try AudioReviewRuntime.withConfig(config) {
                    try tool.run(["scene": .string(scene), "start": 0, "duration": 0.5])
                }
            }
        }
        #expect(AudioReviewMock.requests.isEmpty)
        #expect(decisions.withLock { $0.isEmpty })
    }

    @Test func responseParsingHandlesContentShapesAndErrors() throws {
        let simple: JSONValue = ["choices": [["message": ["content": "Good mix"]]]]
        #expect(try AudioReviewResponse.parse(simple) == "Good mix")
        let parts: JSONValue = [
            "choices": [
                [
                    "message": [
                        "content": [
                            ["type": "text", "text": "Line one"],
                            ["type": "text", "text": "Line two"],
                        ]
                    ]
                ]
            ]
        ]
        #expect(try AudioReviewResponse.parse(parts) == "Line one\nLine two")
        let outputStyle: JSONValue = [
            "output": ["choices": [["message": ["content": [["text": "Output review"]]]]]]
        ]
        #expect(try AudioReviewResponse.parse(outputStyle) == "Output review")
        let empty: JSONValue = ["choices": []]
        #expect(throws: ToolError.self) { _ = try AudioReviewResponse.parse(empty) }
        let errorJSON: JSONValue = ["error": ["message": "bad model"]]
        do {
            _ = try AudioReviewResponse.parse(errorJSON)
            Issue.record("expected a parsing error")
        } catch {
            #expect("\(error)".contains("bad model"))
        }
    }

    @Test func providerHTTPErrorIsSurfacedWithoutKeyLeak() throws {
        let project = try makeAudioReviewProject()
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let tool = server.audioReviewTool()
        let decisions = OSAllocatedUnfairLock(initialState: [AuthorizationPolicy.Request]())
        server.authorization.approve = { request in
            decisions.withLock { $0.append(request) }
            return true
        }
        AudioReviewMock.reset()
        AudioReviewMock.respond(#"{"error":{"message":"invalid API key"}}"#, status: 401)
        let config = try audioReviewConfig()
        do {
            _ = try AudioReviewRuntime.withConfig(config) {
                try tool.run(["src": "voice.wav", "start": 0, "duration": 0.5])
            }
            Issue.record("expected HTTP failure")
        } catch {
            #expect("\(error)".contains("HTTP 401"))
            #expect("\(error)".contains("invalid API key"))
            #expect(!"\(error)".contains("sk-review-test"))
        }
        #expect(AudioReviewMock.requests.count == 1)
        #expect(decisions.withLock { $0.count } == 1)
    }
}
