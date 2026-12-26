import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

/// Captures POST bodies so tests can prove what was (or was not) uploaded.
final class GenMock: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var posts: [String] = []
    nonisolated(unsafe) static var bodies: [String: Data] = [:]
    nonisolated(unsafe) static var reject: Set<String> = []
    nonisolated(unsafe) static var png = Data()

    static func reset() {
        posts = []; bodies = [:]; reject = []; png = Data()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let u = request.url!.absoluteString
        func reply(_ code: Int, _ body: Data, _ type: String = "application/json") {
            client?.urlProtocol(
                self,
                didReceive: HTTPURLResponse(
                    url: request.url!, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": type])!,
                cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
        if request.httpMethod == "POST" {
            Self.posts.append(u)
            Self.bodies[u] = requestBody()
            if u.contains("alibaba.test") {
                reply(
                    200,
                    Data(
                        #"{"output":{"choices":[{"message":{"content":[{"image":"https://cdn.test/out.png"}]}}]}}"#
                            .utf8))
            } else if GenMock.reject.contains(where: { u.hasSuffix("/" + $0) }) {
                reply(
                    422,
                    Data(#"{"detail":[{"loc":["body","image_urls"],"msg":"references not supported"}]}"#.utf8))
            } else {
                reply(
                    200,
                    Data(
                        #"{"request_id":"r1","status_url":"https://queue.test/fal-ai/x/requests/r1/status","response_url":"https://queue.test/fal-ai/x/requests/r1"}"#
                            .utf8))
            }
        } else if u.hasSuffix("/status") {
            reply(200, Data(#"{"status":"COMPLETED"}"#.utf8))
        } else if u.hasSuffix("/r1") {
            reply(200, Data(#"{"images":[{"url":"https://cdn.test/out.png"}]}"#.utf8))
        } else {
            reply(200, GenMock.png, "image/png")
        }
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

final class StyleFake: ImageProvider, @unchecked Sendable {
    var name: String { "style-fake" }
    var lastPrompt = ""
    var lastOptions = GenerateOptions()
    var lastRefs: [CGImage] = []
    var opaqueCutout = false

    func generate(prompt: String, width: Int, height: Int, seed: Int?) async throws -> CGImage {
        try await generate(prompt: prompt, width: width, height: height, seed: seed, options: GenerateOptions()).image
    }

    func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions
    ) async throws -> GeneratedImage {
        try await generate(
            prompt: prompt, width: width, height: height, seed: seed, options: options, references: [])
    }

    func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions, references: [CGImage]
    ) async throws -> GeneratedImage {
        lastPrompt = prompt; lastOptions = options; lastRefs = references
        return GeneratedImage(image: generationImage(width, height, 0.2, 0.3, 0.8), model: "fake/model")
    }

    func fill(image: CGImage, mask: CGImage, prompt: String, seed: Int?) async throws -> CGImage {
        throw ImageAIError.unsupported("style-fake")
    }

    func removeBackground(image: CGImage) async throws -> CGImage {
        generationImage(image.width, image.height, 0.2, 0.3, 0.8, alpha: opaqueCutout ? 1 : 0.5)
    }

    func upscale(image: CGImage, factor: Int) async throws -> CGImage {
        throw ImageAIError.unsupported("style-fake")
    }
}

func generationImage(_ w: Int, _ h: Int, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1) -> CGImage {
    let ctx = ImageData.context(w, h)!
    ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: alpha))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}
