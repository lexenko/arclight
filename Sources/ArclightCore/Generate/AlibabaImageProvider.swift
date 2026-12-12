import CoreGraphics
import Foundation

/// Generates images using Alibaba Cloud Model Studio Token Plan (`qwen-image-3.0-pro`, `wan2.7-image`,
/// `wan2.7-image-pro`) via DashScope's synchronous multimodal-generation endpoint.
public struct AlibabaImageProvider: ImageProvider {
    public let name = "Alibaba Token Plan"
    let key: String
    let model: String
    let endpoint: URL
    let session: URLSession

    public static let defaultBase = "https://token-plan.ap-southeast-1.maas.aliyuncs.com"
    public static let generationPath = "/api/v1/services/aigc/multimodal-generation/generation"

    public init(
        key: String, model: String = ModelCatalog.defaultAlibabaImage,
        baseURL: String? = nil, session: URLSession = .shared
    ) {
        self.key = key
        self.model = Self.apiModelName(model)
        self.endpoint = Self.resolveEndpoint(baseURL: baseURL)
        self.session = session
    }

    public func generating(with model: String) -> AlibabaImageProvider {
        AlibabaImageProvider(key: key, model: model, baseURL: endpoint.absoluteString, session: session)
    }

    /// Maps catalog IDs (`"alibaba/qwen-image-3.0-pro"`) or bare IDs (`"qwen-image-3.0-pro"`) to the API model name.
    public static func apiModelName(_ id: String) -> String {
        if id.hasPrefix("alibaba/") { return String(id.dropFirst("alibaba/".count)) }
        return id
    }

    /// Resolves any base URL (bare host, `/compatible-mode/v1`, or full generation path) to the multimodal endpoint.
    public static func resolveEndpoint(baseURL: String?) -> URL {
        let raw = (baseURL ?? defaultBase).trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.contains("/services/aigc/"), let u = URL(string: raw) { return u }
        let stripped = raw
            .replacingOccurrences(of: "/compatible-mode/v1", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let base = stripped.isEmpty ? defaultBase : stripped
        return URL(string: base + generationPath) ?? URL(string: defaultBase + generationPath)!
    }

    /// Formats requested dimensions for the model: `wan2.7-image*` uses `"1K"` / `"2K"`, while `qwen-image*` uses
    /// `"W*H"` rounded to valid aspect dimensions.
    public static func sizeParameter(model: String, width: Int, height: Int) -> String {
        let m = apiModelName(model).lowercased()
        if m.hasPrefix("wan") {
            let maxEdge = max(width, height)
            return maxEdge >= 1600 ? "2K" : "1K"
        }
        // Qwen Image 3.0 accepts "W*H" pixel dimensions (clamped to multiples of 16 within 512..2048).
        let aspect = Double(max(1, width)) / Double(max(1, height))
        let targetArea = Double(min(max(width * height, 512 * 512), 1664 * 1024))
        let w = max(512, min(2048, Int((sqrt(targetArea * aspect) / 16.0).rounded()) * 16))
        let h = max(512, min(2048, Int((sqrt(targetArea / aspect) / 16.0).rounded()) * 16))
        return "\(w)*\(h)"
    }

    public func generate(prompt: String, width: Int, height: Int, seed: Int?) async throws -> CGImage {
        try await generate(prompt: prompt, width: width, height: height, seed: seed, options: GenerateOptions()).image
    }

    public func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions
    ) async throws -> GeneratedImage {
        let chosen = model.isEmpty || model == ModelCatalog.auto ? Self.apiModelName(ModelCatalog.defaultAlibabaImage) : model
        let size = Self.sizeParameter(model: chosen, width: width, height: height)
        var params: [String: JSONValue] = [
            "size": .string(size),
            "n": 1,
            "watermark": false,
        ]
        if let seed { params["seed"] = .number(Double(seed)) }
        for (k, v) in options.extra { params[k] = v }

        let body: JSONValue = [
            "model": .string(chosen),
            "input": [
                "messages": [
                    [
                        "role": "user",
                        "content": [["text": .string(prompt)]],
                    ]
                ]
            ],
            "parameters": .object(params),
        ]

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 120
        req.httpBody = try JSONEncoder().encode(body)

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = String(decoding: data, as: UTF8.self)
            throw ImageAIError.failed("Alibaba Token Plan returned HTTP \(code): \(msg.prefix(300))")
        }

        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        guard let urlStr = Self.imageURL(in: json), let imageURL = URL(string: urlStr) else {
            let detail = json["message"]?.string ?? json["code"]?.string ?? "no image URL in response"
            throw ImageAIError.failed("Alibaba Token Plan: \(detail)")
        }

        let (imgData, imgResp) = try await session.data(from: imageURL)
        let imgCode = (imgResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(imgCode) else {
            throw ImageAIError.failed("Failed to download generated image (HTTP \(imgCode))")
        }
        var image = try ImageData.decode(imgData)
        if options.transparent {
            image = (try? LocalVisionProvider().removeBackground(image: image)) ?? image
        }
        return GeneratedImage(image: image, model: "alibaba/\(chosen)")
    }

    public func fill(image: CGImage, mask: CGImage, prompt: String, seed: Int?) async throws -> CGImage {
        throw ImageAIError.unsupported("Alibaba Token Plan doesn't support mask inpainting; add a fal.ai key for Fill/Expand")
    }

    public func removeBackground(image: CGImage) async throws -> CGImage {
        try LocalVisionProvider().removeBackground(image: image)
    }

    public func upscale(image: CGImage, factor: Int) async throws -> CGImage {
        throw ImageAIError.unsupported("Alibaba Token Plan doesn't support upscaling; add a fal.ai key for Upscale")
    }

    /// Extracts the generated image URL from DashScope's `output.choices[0].message.content[*].image` (or OpenAI `data[0].url`).
    static func imageURL(in json: JSONValue) -> String? {
        if let choices = json["output"]?["choices"]?.array {
            for c in choices {
                for item in c["message"]?["content"]?.array ?? [] {
                    if let u = item["image"]?.string, !u.isEmpty { return u }
                }
            }
        }
        if let results = json["output"]?["results"]?.array {
            for r in results {
                if let u = r["url"]?.string, !u.isEmpty { return u }
            }
        }
        if let data = json["data"]?.array {
            for d in data {
                if let u = d["url"]?.string, !u.isEmpty { return u }
            }
        }
        return nil
    }
}
