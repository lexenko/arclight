import Foundation

/// Requests carrying credentials or project data stay at the approved destination.
/// Provider-generated media URLs are fetched separately, without the provider key.
package enum ProviderHTTP {
    package static func accepts(_ url: URL, allowLocalHTTP: Bool = false) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty, url.user == nil, url.password == nil,
            url.fragment == nil, url.scheme != nil
        else { return false }
        if url.scheme?.lowercased() == "https" { return true }
        return allowLocalHTTP && url.scheme?.lowercased() == "http"
            && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host)
    }

    /// Both status and result URLs come from response JSON, outside our trust boundary.
    static func sameOrigin(_ url: URL, as base: URL) -> Bool {
        accepts(base) && accepts(url) && url.host?.lowercased() == base.host?.lowercased()
            && (url.port ?? 443) == (base.port ?? 443)
    }

    package static func data(
        for request: URLRequest, session: URLSession, allowLocalHTTP: Bool = false
    )
        async throws -> (Data, URLResponse)
    {
        guard let url = request.url, accepts(url, allowLocalHTTP: allowLocalHTTP) else { throw URLError(.badURL) }
        return try await session.data(for: request, delegate: RejectRedirects())
    }

    static func bytes(
        for request: URLRequest, session: URLSession, allowLocalHTTP: Bool = false
    )
        async throws -> (URLSession.AsyncBytes, URLResponse)
    {
        guard let url = request.url, accepts(url, allowLocalHTTP: allowLocalHTTP) else { throw URLError(.badURL) }
        return try await session.bytes(for: request, delegate: RejectRedirects())
    }
}

final class RejectRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
