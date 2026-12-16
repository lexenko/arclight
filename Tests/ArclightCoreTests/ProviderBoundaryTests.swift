import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct ProviderBoundaryTests {
    @Test func queueCredentialsStayOnTheConfiguredOrigin() throws {
        let provider = FalProvider(key: "fixture", base: URL(string: "https://queue.test")!)
        for raw in ["https://queue.test/jobs/1", "https://QUEUE.test:443/result?id=1"] {
            let request = try provider.request(URL(string: raw)!)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Key fixture")
        }
        for raw in [
            "https://queue.test.example/status", "https://queue.test:8443/result", "http://queue.test/status",
            "https://queue.test@other.test/status", "https://user:pass@queue.test/jobs", "file:///tmp/status",
            "https://queue.test/status#fragment", "/status",
        ] {
            #expect(throws: ImageAIError.self) { try provider.request(URL(string: raw)!) }
        }
    }

    @Test func onlyLocalChatCanOptIntoHTTP() {
        let local = URL(string: "http://127.0.0.1:8080/v1")!
        #expect(!ProviderHTTP.accepts(local))
        #expect(ProviderHTTP.accepts(local, allowLocalHTTP: true))
        for raw in ["http://localhost.example", "http://localhost@evil.test", "http://192.168.1.1", "ftp://localhost"] {
            #expect(!ProviderHTTP.accepts(URL(string: raw)!, allowLocalHTTP: true))
        }
    }

    @Test func backendIdentitySeparatesFieldsAndCredentials() {
        func identity(_ path: String, _ model: String, _ key: String? = nil) -> BackendIdentity {
            BackendIdentity(connection: .codex(path: path, model: model), effort: .medium, key: key)
        }
        #expect(identity("a|b", "c") != identity("a", "b|c"))
        #expect(identity("a", "b", "old") != identity("a", "b", "new"))
        #expect(identity("a", "b", "key") == identity("a", "b", "key"))
    }

    @Test func gatewayHistoryIsScopedToTheResolvedEndpoint() throws {
        let first = BackendConnection.gateway(model: "a", baseURL: "https://first.test/v1")
        let second = BackendConnection.gateway(model: "b", baseURL: "https://first.test/v1/messages")
        let other = BackendConnection.gateway(model: "a", baseURL: "https://other.test/v1")
        let destination = try #require(first.historyDestination)
        #expect(!destination.contains("first.test"))
        #expect(second.historyDestination == destination)
        #expect(other.historyDestination != destination)
    }

    @Test func unrelatedSettingsDoNotInvalidateTheActiveConnection() throws {
        let box = try TempProject()
        defer { box.remove() }
        ChatSettings.withOverrideURL(box.url.appendingPathComponent("settings.json")) {
            ChatSettings.codexModel = "chosen"
            let connection = BackendConnection.current(.codex)
            ChatSettings.gatewayModel = "different"
            #expect(BackendConnection.current(.codex) == connection)
            ChatSettings.codexModel = "new"
            #expect(BackendConnection.current(.codex) != connection)
        }
    }
}
