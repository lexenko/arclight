import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized) struct CodexChatTests {
    @Test func modelCatalogReadsConfigAndCacheAndFallsBackCleanly() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let missing = CodexModelCatalog.load(codexHome: dir.appendingPathComponent("absent"), environment: [:])
        #expect(missing.current == nil)
        #expect(missing.models == CodexModelCatalog.fallbackModels)
        #expect(CodexModelCatalog.shortName("gpt-5.3-codex-2026-02") == "GPT-5.3 Codex")
        #expect(CodexModelCatalog.contextWindow(for: "gpt-5.4") == 1_050_000)

        let toml = """
            # primary setting
            model_reasoning_effort = "medium"
            model = "gpt-5.3-codex" # active model

            [profiles.fast]
            model = "o3"
            """
        try Data(toml.utf8).write(to: dir.appendingPathComponent("config.toml"))

        let cache: JSONValue = [
            "models": [
                [
                    "slug": "gpt-5.4",
                    "display_name": "GPT-5.4",
                    "description": "Frontier model",
                    "context_window": 1_050_000,
                    "visibility": "list",
                ],
                [
                    "slug": "hidden-internal",
                    "display_name": "Hidden",
                    "visibility": "hide",
                ],
                [
                    "slug": "o3",
                    "display_name": "o3",
                    "description": "Reasoning",
                    "context_window": 200_000,
                    "visibility": "list",
                ],
            ]
        ]
        try JSONEncoder().encode(cache).write(to: dir.appendingPathComponent("models_cache.json"))

        let loaded = CodexModelCatalog.load(codexHome: dir, environment: [:])
        #expect(loaded.current == "gpt-5.3-codex")
        #expect(loaded.models.map(\.id) == ["gpt-5.3-codex", "gpt-5.4", "o3"])
        #expect(!loaded.models.contains { $0.id == "hidden-internal" })
        #expect(CodexModelCatalog.displayName(for: "gpt-5.4", in: loaded) == "GPT-5.4")
        #expect(CodexModelCatalog.contextWindow(for: "o3", in: loaded) == 200_000)
    }

    @Test func settingsAndLocatorSupportCodex() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        ChatSettings.withOverrideURL(dir.appendingPathComponent("chat.json")) {
            ChatSettings.backend = .codex
            ChatSettings.codexPath = "/usr/local/bin/codex"
            ChatSettings.codexModel = "  gpt-5.4 \n"
            #expect(ChatSettings.backend == .codex)
            #expect(ChatSettings.codexPath == "/usr/local/bin/codex")
            #expect(ChatSettings.codexModel == "gpt-5.4")
            ChatSettings.codexModel = "   "
            #expect(ChatSettings.codexModel == "")
            ChatSettings.codexPath = ""
            #expect(ChatSettings.codexPath == "")
        }

        let script = dir.appendingPathComponent("codex")
        let body = """
            #!/bin/sh
            echo "codex-cli 0.42.0"
            """
        try Data(body.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let located = CLILocator.locateCodex(custom: script.path)
        #expect(located == script)
        #expect(CLILocator.codexVersion(script) == "codex-cli 0.42.0")
        #expect(CLILocator.locateCodex(custom: dir.appendingPathComponent("missing").path) == nil)
    }

    @Test func backendBuildsExpectedArgumentsAndPrompts() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-args-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let proj = dir.appendingPathComponent("My \"Spot\" Project.arclight")
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)

        let img = try ChatAttachment.store(data: Data([0x89, 0x50, 0x4E, 0x47]), name: "ref.png", project: proj)
        let txt = try ChatAttachment.store(data: Data("title: Hello".utf8), name: "copy.txt", project: proj)
        let pdf = try ChatAttachment.store(data: Data("%PDF-1.4".utf8), name: "brief.pdf", project: proj)
        let bin = try ChatAttachment.store(data: Data([0, 1, 2, 0]), name: "clip.mov", project: proj)

        let backend = CodexChatBackend(
            executable: URL(fileURLWithPath: "/usr/local/bin/codex"),
            model: "gpt-5.4",
            effort: .high,
            projectPath: proj.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight",
            session: nil)

        let first = backend.arguments(resume: nil, images: [img.path], approveMCP: true)
        #expect(first.prefix(3) == ["exec", "--json", "--skip-git-repo-check"])
        #expect(first.contains("sandbox_mode=\"read-only\""))
        #expect(first.contains("model_reasoning_effort=\"high\""))
        #expect(first.contains { $0.contains("\"--native-image-gen\"") })
        #expect(first.contains("mcp_servers.arclight.enabled=true"))
        #expect(first.contains("mcp_servers.arclight.default_tools_approval_mode=\"approve\""))
        #expect(first.contains { $0.contains("My \\\"Spot\\\" Project.arclight") })
        #expect(first.suffix(5) == ["--model", "gpt-5.4", "--image", img.path, "-"])

        let resumed = backend.arguments(resume: "thread-99", images: [img.path], approveMCP: false)
        #expect(!resumed.contains { $0.contains("default_tools_approval_mode") })
        #expect(resumed.suffix(5) == ["resume", "--image", img.path, "thread-99", "-"])

        let built = CodexChatBackend.promptText(
            "Animate the hero", attachments: [img, txt, pdf, bin], context: "<editor>s1</editor>",
            systemPrompt: "SYSTEM GUIDE")
        #expect(built.images == [img.path])
        #expect(built.prompt.contains("<arclight_instructions>\nSYSTEM GUIDE\n</arclight_instructions>"))
        #expect(built.prompt.contains("<editor>s1</editor>"))
        #expect(built.prompt.contains("<file name=\"copy.txt\">\ntitle: Hello\n</file>"))
        #expect(built.prompt.contains("[Attached PDF file at \(pdf.path)]"))
        #expect(built.prompt.contains("clip.mov: \(bin.path) (not readable in the chat; import it to use it)"))
        #expect(built.prompt.contains("asset_import"))
        #expect(built.prompt.hasSuffix("Animate the hero"))
    }

    @Test func backendResolvesContextWindowFromModelsCacheJSON() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-ctx-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        try Data("model = \"gpt-6.2-sol\"\n".utf8).write(to: dir.appendingPathComponent("config.toml"))
        let cache: JSONValue = [
            "models": [
                [
                    "slug": "gpt-6.3-astra",
                    "display_name": "GPT-6.3-Astra",
                    "context_window": 272_000,
                    "visibility": "list",
                ],
                [
                    "slug": "gpt-6.2-sol",
                    "display_name": "GPT-6.2-Sol",
                    "context_window": 500_000,
                    "visibility": "list",
                ],
            ]
        ]
        try JSONEncoder().encode(cache).write(to: dir.appendingPathComponent("models_cache.json"))

        let catalog = CodexModelCatalog.load(codexHome: dir, environment: [:])
        #expect(CodexModelCatalog.contextWindow(for: "gpt-6.3-astra", in: catalog) == 272_000)
        #expect(CodexModelCatalog.contextWindow(for: "gpt-6.2-sol", in: catalog) == 500_000)

        let mock = dir.appendingPathComponent("mock-codex")
        let countFile = dir.appendingPathComponent("turn-count")
        let script = """
            #!/bin/sh
            cat >/dev/null
            COUNT_FILE="\(countFile.path)"
            N=0
            if [ -f "$COUNT_FILE" ]; then N=$(cat "$COUNT_FILE"); fi
            N=$((N + 1))
            echo "$N" > "$COUNT_FILE"
            echo '{"type":"thread.started","thread_id":"th-ctx"}'
            echo '{"type":"turn.started"}'
            if [ "$N" -eq 1 ]; then
              echo '{"type":"turn.completed","usage":{"input_tokens":1000,"cached_input_tokens":200,"output_tokens":50}}'
            else
              echo '{"type":"turn.completed","usage":{"input_tokens":1600,"cached_input_tokens":500,"output_tokens":90}}'
            fi
            """
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)

        let backend = CodexChatBackend(
            executable: mock, model: "gpt-6.3-astra", effort: .medium, projectPath: dir.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight", session: nil, catalog: catalog)

        let c1 = ChatEventRecorder()
        try await backend.send("One", attachments: [], context: nil) { c1.add($0) }
        #expect(
            c1.events.contains(
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-6.3-astra",
                        tokens: ChatTokens(input: 800, output: 50, cacheRead: 200),
                        contextWindow: 272_000))))

        let c2 = ChatEventRecorder()
        try await backend.send("Two", attachments: [], context: nil) { c2.add($0) }
        #expect(
            c2.events.contains(
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-6.3-astra",
                        tokens: ChatTokens(input: 300, output: 40, cacheRead: 300),
                        contextWindow: 272_000))))
    }
}
