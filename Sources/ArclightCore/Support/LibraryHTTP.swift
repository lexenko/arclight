import Foundation

enum LibraryHTTP {
    static func get(_ url: URL, session: URLSession, failure: (Int) -> String) async throws -> Data {
        var r = URLRequest(url: url)
        r.setValue("Arclight", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 60
        let (data, resp) = try await session.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(code) else { throw ImageAIError.failed(failure(code)) }
        return data
    }
}
