import CoreGraphics
import Foundation

public struct FalProvider: ImageProvider {
    public struct Models: Codable, Equatable, Sendable {
        public var generate = ModelCatalog.auto
        public var fill = "fal-ai/flux-pro/v1/fill"
        public var removeBackground = "fal-ai/birefnet"
        public var upscale = "fal-ai/esrgan"
        public var depth = "fal-ai/image-preprocessors/depth-anything/v2"
        public var model3D = ModelCatalog.auto
        public init() {}

        static let oldDefaults = ["fal-ai/flux/dev", "fal-ai/trellis"]

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Models()
            func pick(_ v: String?, _ def: String) -> String {
                v.map { Self.oldDefaults.contains($0) ? def : $0 } ?? def
            }
            generate = pick(try c.decodeIfPresent(String.self, forKey: .generate), d.generate)
            fill = try c.decodeIfPresent(String.self, forKey: .fill) ?? d.fill
            removeBackground = try c.decodeIfPresent(String.self, forKey: .removeBackground) ?? d.removeBackground
            upscale = try c.decodeIfPresent(String.self, forKey: .upscale) ?? d.upscale
            depth = try c.decodeIfPresent(String.self, forKey: .depth) ?? d.depth
            model3D = pick(try c.decodeIfPresent(String.self, forKey: .model3D), d.model3D)
        }
    }

    public var name: String { "fal.ai" }
    let key: String
    let models: Models
    let session: URLSession
    let base: URL
    /// Called immediately before each billable submission, including fallback models.
    public var authorizeSubmission: (@Sendable (String) throws -> Void)?
    var poll: TimeInterval = 0.8
    var timeout: TimeInterval = 180

    public init(
        key: String, models: Models = Models(), session: URLSession = .shared,
        base: URL = URL(string: "https://queue.fal.run")!
    ) {
        self.key = key; self.models = models; self.session = session; self.base = base
    }

    public func generate(prompt: String, width: Int, height: Int, seed: Int?) async throws -> CGImage {
        try await generate(prompt: prompt, width: width, height: height, seed: seed, options: GenerateOptions()).image
    }

    public func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions
    ) async throws -> GeneratedImage {
        try await generate(
            prompt: prompt, width: width, height: height, seed: seed, options: options, references: [])
    }

    /// Models that accept reference images for conditioning. Keep conservative: an unlisted model
    /// generates from the prompt only and says so, rather than silently dropping the references.
    static let referenceEndpoints = [
        "bytedance/seedream/v5.5/text-to-image": "bytedance/seedream/v5.5/edit",
        "fal-ai/flux-2-pro": "fal-ai/flux-2-pro/edit",
    ]

    static func supportsReferences(_ model: String) -> Bool { referenceEndpoints[model] != nil }

    public func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions, references: [CGImage]
    ) async throws -> GeneratedImage {
        var warnings: [String] = []
        var refs = references
        let auto = models.generate == ModelCatalog.auto
        var first =
            auto ? ModelCatalog.pick(options.purpose, transparent: options.transparent) : models.generate
        if !refs.isEmpty {
            if !Self.supportsReferences(first) {
                if auto {
                    first = ModelCatalog.defaultImage
                    warnings.append("auto picked \(first) for reference conditioning")
                } else {
                    warnings.append(
                        "model \(first) can't condition on reference images; generated from the prompt only — references were not uploaded"
                    )
                    refs = []
                }
            }
            if !refs.isEmpty, !options.uploadReferences {
                throw ImageAIError.failed(
                    "conditioning on reference images uploads them to fal.ai — pass upload_references:true only with the user's explicit consent"
                )
            }
        }
        var queue = [first]
        if options.fallback {
            let chain = ModelCatalog.fallbacks(after: first, transparent: options.transparent)
            queue += refs.isEmpty ? chain : chain.filter(Self.supportsReferences)
        }
        var failed: [String] = []
        var lastError: Error?
        for model in queue {
            do {
                var body = Self.generateInput(
                    model: model, prompt: prompt, width: width, height: height, seed: seed, options: options)
                if !refs.isEmpty {
                    body["image_urls"] = .array(try refs.map { .string(try ImageData.dataURI($0)) })
                }
                let endpoint = refs.isEmpty ? model : (Self.referenceEndpoints[model] ?? model)
                let img = try await run(endpoint, body)
                return GeneratedImage(image: img, model: endpoint, failed: failed, warnings: warnings)
            } catch let e as ImageAIError {
                guard case .http(let code, let body) = e, Self.isRequestError(code) else { throw e }
                failed.append("\(model): HTTP \(code) \(Self.reason(body))")
                lastError = e
            }
        }
        throw lastError ?? ImageAIError.failed("fal.ai: no model to try")
    }

    static func isRequestError(_ code: Int) -> Bool { (400..<500).contains(code) && ![401, 403, 429].contains(code) }

    static func reason(_ body: String) -> String {
        if let v = try? JSONDecoder().decode(JSONValue.self, from: Data(body.utf8)),
            let d = v["detail"]?.array?.first, let m = d["msg"]?.string
        {
            let loc = d["loc"]?.array?.compactMap(\.string).filter { $0 != "body" }.joined(separator: ".") ?? ""
            return loc.isEmpty ? m : "\(loc): \(m)"
        }
        return String(body.prefix(120))
    }

    public func generating(with model: String) -> FalProvider {
        var m = models
        m.generate = model
        var p = FalProvider(key: key, models: m, session: session, base: base)
        p.poll = poll; p.timeout = timeout; p.authorizeSubmission = authorizeSubmission
        return p
    }

    public func modelling(with model: String) -> FalProvider {
        var m = models
        m.model3D = model
        var p = FalProvider(key: key, models: m, session: session, base: base)
        p.poll = poll; p.timeout = timeout; p.authorizeSubmission = authorizeSubmission
        return p
    }

    public static func isModelID(_ s: String) -> Bool {
        let parts = s.split(separator: "/", omittingEmptySubsequences: false)
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-._")
        return parts.count >= 2 && s.count <= 120
            && parts.allSatisfy {
                !$0.isEmpty && $0 != "." && $0 != ".." && String($0).unicodeScalars.allSatisfy(ok.contains)
            }
    }

    static func generateInput(
        model: String, prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions = GenerateOptions()
    ) -> [String: JSONValue] {
        let entry = ModelCatalog.entry(model)
        var body: [String: JSONValue] = ["prompt": .string(prompt), "num_images": 1, "output_format": "png"]
        switch entry?.sizing ?? ModelCatalog.flexibleSize {
        case .pixels(let m, let area):
            let (w, h) = ModelCatalog.fit(width, height, multiple: m, area: area)
            body["image_size"] = ["width": .number(Double(w)), "height": .number(Double(h))]
        case .aspect(let ratios, let resolution):
            body["aspect_ratio"] = .string(ModelCatalog.nearestRatio(width, height, in: ratios))
            body["resolution"] = .string(resolution)
        }
        if entry == nil || entry?.seed == true, let seed { body["seed"] = .number(Double(seed)) }
        if entry == nil { body["enable_safety_checker"] = true }
        for (k, v) in entry?.defaults ?? [:] { body[k] = v }
        if options.transparent, entry?.transparent == true { body["background"] = "transparent" }
        if let q = options.quality, entry?.defaults["quality"] != nil { body["quality"] = .string(q) }
        for (k, v) in options.extra where k != "prompt" { body[k] = v }
        return body
    }

    public func fill(image: CGImage, mask: CGImage, prompt: String, seed: Int?) async throws -> CGImage {
        var body: [String: JSONValue] = [
            "prompt": .string(prompt), "image_url": .string(try ImageData.dataURI(image)),
            "mask_url": .string(try ImageData.dataURI(mask)), "output_format": "png",
        ]
        if let seed { body["seed"] = .number(Double(seed)) }
        return try await run(models.fill, body)
    }

    public func removeBackground(image: CGImage) async throws -> CGImage {
        try await run(models.removeBackground, ["image_url": .string(try ImageData.dataURI(image))])
    }

    public func upscale(image: CGImage, factor: Int) async throws -> CGImage {
        try await run(
            models.upscale, ["image_url": .string(try ImageData.dataURI(image)), "scale": .number(Double(factor))])
    }

    public func depth(image: CGImage) async throws -> CGImage {
        try await run(models.depth, ["image_url": .string(try ImageData.dataURI(image))])
    }

    public func model3D(image: CGImage) async throws -> Data {
        var p = self
        p.timeout = max(timeout, 600)
        let model = models.model3D == ModelCatalog.auto ? ModelCatalog.defaultModel3D : models.model3D
        let result = try await p.result(model, Self.model3DInput(model: model, image: try ImageData.dataURI(image)))
        guard let url = FalProvider.modelURL(in: result) else {
            throw ImageAIError.failed("fal.ai: no model in the result")
        }
        return try await download(url)
    }

    static func model3DInput(model: String, image: String) -> [String: JSONValue] {
        let e = ModelCatalog.entry(model)
        var body = e?.defaults ?? [:]
        body[e?.imageField ?? "image_url"] = e?.imageList == true ? [.string(image)] : .string(image)
        return body
    }

    static func modelURL(in v: JSONValue) -> String? {
        for k in ["model_glb", "model_mesh", "pbr_model", "glb", "model", "mesh"] {
            if let u = v[k]?["url"]?.string ?? v[k]?.string { return u }
        }
        return nil
    }

    func request(_ url: URL, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard ProviderHTTP.sameOrigin(url, as: base) else {
            throw ImageAIError.failed("fal.ai: refused a queue URL outside the configured origin")
        }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("Key \(key)", forHTTPHeaderField: "Authorization")
        if let body {
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        r.timeoutInterval = 60
        return r
    }

    func json(_ r: URLRequest) async throws -> JSONValue {
        let (data, resp) = try await ProviderHTTP.data(for: r, session: session)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw code == 401 || code == 403
                ? ImageAIError.failed("fal.ai rejected the API key (HTTP \(code)) — check it in Settings ▸ AI")
                : ImageAIError.http(code, String(decoding: data, as: UTF8.self))
        }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    func run(_ model: String, _ input: [String: JSONValue]) async throws -> CGImage {
        let result = try await self.result(model, input)
        guard let urlString = FalProvider.imageURL(in: result) else {
            throw ImageAIError.failed("fal.ai: no image in the result")
        }
        return try ImageData.decode(try await download(urlString))
    }

    func result(_ model: String, _ input: [String: JSONValue]) async throws -> JSONValue {
        try Task.checkCancellation()
        try authorizeSubmission?(model)
        try Task.checkCancellation()
        let submitURL = base.appendingPathComponent(model)
        let submitted = try await json(
            request(submitURL, method: "POST", body: try JSONEncoder().encode(JSONValue.object(input))))
        guard let statusURL = submitted["status_url"]?.string.flatMap(URL.init(string:)),
            let responseURL = submitted["response_url"]?.string.flatMap(URL.init(string:))
        else { throw ImageAIError.failed("fal.ai: unexpected submit response") }
        let start = Date()
        while true {
            let st = try await json(request(statusURL))
            let status = st["status"]?.string ?? ""
            if status == "COMPLETED" {
                if let e = st["error"]?.string { throw ImageAIError.failed("fal.ai: \(e)") }
                break
            }
            if !["IN_QUEUE", "IN_PROGRESS"].contains(status) {
                throw ImageAIError.failed("fal.ai: status \(status.isEmpty ? "unknown" : status)")
            }
            if Date().timeIntervalSince(start) > timeout { throw ImageAIError.failed("fal.ai: timed out") }
            try await Task.sleep(nanoseconds: UInt64(poll * 1_000_000_000))
        }
        return try await json(request(responseURL))
    }

    func download(_ urlString: String) async throws -> Data {
        try await ImageHTTP.download(urlString, session: session, provider: name)
    }

    static func imageURL(in v: JSONValue) -> String? {
        v["images"]?.array?.first?["url"]?.string ?? v["image"]?["url"]?.string
    }
}
