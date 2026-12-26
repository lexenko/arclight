import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite struct ChatModelBrowserTests {
    @Test func aToolbarLookupDoesNotRunAVersionProbe() {
        let codex = BackendConnection.codex(path: "/custom", model: "")
        let cli = BackendConnection.cli(path: "/other", model: .sonnet)
        #expect(ChatCatalogSource(codex, inSettings: true) == .codex(checkPath: "/custom"))
        #expect(ChatCatalogSource(codex, inSettings: false) == .codex(checkPath: nil))
        #expect(ChatCatalogSource(cli, inSettings: true) == .claude(path: "/other"))
        #expect(ChatCatalogSource(cli, inSettings: false) == nil)
        #expect(ChatCatalogSource(.api(model: .opus, web: true), inSettings: true) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func aSlowLookupCannotOverwriteANewPathOrAnExplicitRetry() async throws {
        let initial = BackendConnection.acp(kind: .hermes, path: "/old", model: "")
        for next in [
            BackendConnection.acp(kind: .hermes, path: "/new", model: ""),
            .acp(kind: .gemini, path: "/old", model: ""), initial,
        ] {
            let browser = ChatModelBrowser(inSettings: true, connection: initial)
            let (started, signal) = AsyncStream<Void>.makeStream()
            let (gate, release) = AsyncStream<Void>.makeStream()
            let pending = try #require(
                browser.update(initial, reason: .appear) { _, _ in
                    signal.yield()
                    for await _ in gate { break }
                    return .init(found: "obsolete", acp: .init(current: "old"))
                })
            for await _ in started { break }
            #expect(browser.loading)
            let task = browser.update(next, reason: next == initial ? .reload : .settingsChanged) { source, force in
                #expect(source == ChatCatalogSource(next, inSettings: true))
                #expect(force == (next == initial))
                return .init(found: "fresh", acp: .init(current: "provider:current"))
            }
            await task?.value
            release.finish()
            await pending.value
            #expect(browser.catalog.found == "fresh")
            #expect(browser.displayName == "\(browser.backend.title) default (current)")
            #expect(!browser.loading)
        }
    }

    @Test func changingOnlyTheModelKeepsTheExistingCatalogAndUsesTheCorrectLabel() async {
        for settings in [true, false] {
            let choice = BackendConnection.acp(kind: .hermes, path: "/shared", model: "")
            let browser = ChatModelBrowser(inSettings: settings, connection: choice)
            await browser.update(choice, reason: .appear) { _, _ in
                .init(
                    found: "/shared",
                    acp: .init(
                        current: "vendor:first",
                        models: [
                            .init(id: "vendor:second", name: "Second model")
                        ]))
            }?.value
            #expect(browser.displayName == (settings ? "Hermes default (first)" : "first"))
            let updated = BackendConnection.acp(kind: .hermes, path: "/shared", model: "vendor:second")
            let task = browser.update(updated, reason: .settingsChanged) { _, _ in
                Issue.record("Unexpected command lookup")
                return .init()
            }
            #expect(task == nil)
            #expect(browser.displayName == (settings ? "Second model" : "second"))
            #expect(browser.catalog.found == "/shared")
            let api = BackendConnection.api(model: .haiku, web: false)
            await browser.update(api, reason: .settingsChanged) { _, _ in
                Issue.record("An API model does not need a CLI")
                return .init()
            }?.value
            #expect(browser.catalog.found == nil)
            #expect(browser.displayName == ChatModel.haiku.label)
        }
    }

    @Test func codexDefaultAndEndpointModelLabelsUseTheActiveConnection() async throws {
        let choice = BackendConnection.codex(path: "/none", model: "")
        for settings in [true, false] {
            let browser = ChatModelBrowser(inSettings: settings, connection: choice)
            await browser.update(choice, reason: .appear) { _, _ in
                .init(codex: .init(current: "custom"))
            }?.value
            #expect(browser.displayName == (settings ? "Codex default (custom)" : "custom"))
            let endpoint = try #require(ChatEndpoint(kind: .compatible, model: "on device"))
            await browser.update(.compatible(endpoint), reason: .settingsChanged) { _, _ in
                Issue.record("Endpoint settings discover their own models")
                return .init()
            }?.value
            #expect(browser.backend == .compatible)
            #expect(browser.isEndpoint)
            #expect(browser.displayName == "on device")
        }
    }

    @Test func acpRanksTheActiveProviderAndRetainsUnlabelledOptions() {
        let rows: [HermesModelOption] = [
            .init(id: "vendor:first", name: "First", provider: "Alpha"),
            .init(id: "fallback", name: "Manual"),
            .init(id: "second", name: "Beta · Model Lite", provider: "Beta"),
            .init(id: "third", name: "Beta · Model Pro", provider: "Beta"),
        ]
        let search = ChatCatalogSearch(rows, text: "  MoDeL  ", provider: "Beta", acpSelection: "second")
        #expect(search.providers == ["Beta", "Alpha", "Other"])
        #expect(search.matches.map(\.id) == ["second", "third"])
        let other = ChatCatalogSearch(rows, text: "", provider: "Other", acpSelection: "fallback")
        #expect(other.providers == ["Alpha", "Other", "Beta"])
        #expect(other.matches.map(\.id) == ["fallback"])
    }

    @Test func gatewayKeepsProviderOrderAndTheCaseOfCustomIDs() {
        let rows: [GatewayModelOption] = [
            .init(id: "a", name: "First", provider: "Alpha"),
            .init(id: "fallback", name: "Manual"),
            .init(id: "org/Mini", name: "Second", provider: "Beta"),
            .init(id: "third", name: "Third", provider: "Alpha"),
        ]
        let search = ChatCatalogSearch(rows, text: "  Org/Mini\n", provider: nil)
        #expect(search.query == "Org/Mini")
        #expect(search.providers == ["Alpha", "Beta"])
        #expect(search.matches.map(\.id) == ["org/Mini"])
        #expect(ChatCatalogSearch(rows, text: "alpha", provider: nil).matches.map(\.id) == ["a", "third"])
        #expect(ChatCatalogSearch(rows, text: "manual", provider: nil).matches.map(\.id) == ["fallback"])
    }
}
