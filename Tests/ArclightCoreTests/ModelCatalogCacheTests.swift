import Foundation
import Testing

@testable import ArclightCore

private final class CatalogStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host,
            let response = HTTPURLResponse(
                url: url, statusCode: host.hasPrefix("offline") ? 503 : 200,
                httpVersion: nil, headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let json = """
            {"data":[{"type":"language","id":"\(host)/test","tags":["tool-use"]}]}
            """
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite struct ModelCatalogCacheTests {
    @Test func switchingGatewayDoesNotReuseAnotherServersModelsOrPrices() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CatalogStub.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let cache = ModelCatalogCache<URL, [GatewayModelOption]>()
        func ids(_ host: String, force: Bool = false) async -> [String] {
            let url = VercelGatewayCatalog.modelsEndpoint(baseURL: "https://\(host).invalid/v1")
            return await VercelGatewayCatalog.fetch(from: url, force: force, session: session, cache: cache).map(\.id)
        }

        #expect(await ids("alpha", force: true) == ["alpha.invalid/test"])
        #expect(await ids("beta") == ["beta.invalid/test"])
        #expect(await ids("offline", force: true) == VercelGatewayCatalog.fallbackModels.map(\.id))
        #expect(await ids("alpha") == ["alpha.invalid/test"])
    }

    @Test func aStaleReplyCannotReplaceANewerRefresh() async {
        let cache = ModelCatalogCache<String, String>()
        let result = await cache.fetch(from: "a", force: false, usable: { !$0.isEmpty }) {
            let fresh = await cache.fetch(from: "a", force: true, usable: { !$0.isEmpty }) { "new" }
            #expect(fresh == "new")
            return "old"
        }
        #expect(result == "new")
        #expect(cache.latest() == "new")
        let failed = await cache.fetch(from: "a", force: true, usable: { !$0.isEmpty }) { "" }
        #expect(failed == "")
        #expect(cache.latest() == "new")
    }

    @Test func aSingleExecutableCanServeDifferentACPProviders() async {
        let cache = ModelCatalogCache<HermesModelCatalog.Source, String>()
        func fetch(_ provider: ACPProvider, _ path: String, _ content: String) async -> String {
            await cache.fetch(from: .init(path: path, provider: provider), force: false, usable: { _ in true }) {
                content
            }
        }
        #expect(await fetch(.hermes, "/shared", "first") == "first")
        #expect(await fetch(.opencode, "/shared", "second") == "second")
        #expect(await fetch(.hermes, "/other", "third") == "third")
        #expect(await fetch(.hermes, "/shared", "miss") == "first")
    }
}
