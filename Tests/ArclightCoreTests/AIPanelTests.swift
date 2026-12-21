import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct AIPanelTests {
    let here = URL(fileURLWithPath: "/tmp/Here.arclight")

    func agent(_ pid: Int32, _ client: String, project: String?) -> AgentPresence {
        AgentPresence(pid: pid, client: client, project: project)
    }

    @Test func statusPill() {
        let now = Date()
        #expect(AIStatus.compute(agents: [], project: here, now: now).kind == .none)

        var a = agent(1, "claude-code", project: here.path)
        #expect(AIStatus.compute(agents: [a], project: here, now: now).text == "No AI connected")
        a.begin("scene_get", writes: false)
        #expect(AIStatus.compute(agents: [a], project: here, now: now).text == "Claude Code is reading…")
        a.begin("scene_apply", writes: true)
        let s = AIStatus.compute(agents: [a], project: here, now: now)
        #expect(s.kind == .editing && s.text == "Claude Code is editing…" && s.agent == 1)
        a.end(summary: "ok", wrote: true, ok: true, project: here.path, at: now)
        #expect(
            AIStatus.compute(agents: [a], project: here, now: now.addingTimeInterval(60)).text
                == "Claude Code connected")
        #expect(AIStatus.compute(agents: [a], project: here, now: now.addingTimeInterval(3600)).kind == .none)

        var b = agent(2, "cursor", project: "/tmp/Other.arclight")
        b.begin("scene_apply", writes: true)
        #expect(AIStatus.compute(agents: [b], project: here, now: now).kind == .none)
        var c = agent(3, "x", project: nil)
        c.end(summary: "ok", wrote: false, ok: true, project: here.path, at: now)
        #expect(
            AIStatus.compute(agents: [a, b, c], project: here, now: now.addingTimeInterval(60)).text
                == "2 AI agents connected")
    }

    @Test func panelWidthsKeepTheViewport() {
        #expect(PanelWidths.fit(total: 1800, left: 210, right: 360) == PanelWidths(left: 210, right: 360))
        let tight = PanelWidths.fit(total: 950, left: 210, right: 360)
        #expect(tight.left == PanelWidths.mins.left && tight.right < 360)
        #expect(tight.left + tight.right + PanelWidths.minCenter + 2 * PanelWidths.handle <= 950)
        let hiddenBoth = PanelWidths.fit(total: 900, left: 0, right: 0, ai: 420)
        #expect(hiddenBoth == PanelWidths(left: 0, right: 0, ai: 420, aiMaximum: 453))
        let floating = PanelWidths.fit(total: 800, left: 0, right: 320, ai: 420)
        #expect(floating.autoFloat && floating.ai == 0 && floating.right == 320)
        for width: CGFloat in [1100, 1240, 1241, 1400] {
            let fit = PanelWidths.fit(total: width, left: 210, right: 360, ai: 420)
            #expect(fit.autoFloat == (width < 1241))
            #expect(fit.ai == 0 || fit.ai >= 320)
            let handles: CGFloat = fit.autoFloat ? 2 : 3
            #expect(fit.left + fit.right + fit.ai + handles * PanelWidths.handle + PanelWidths.minCenter <= width)
        }
    }

    @Test func shortModelFormatsReadableLabel() {
        #expect(ChatLine.shortModel("claude-opus-5-5") == "Opus 5.5")
        #expect(ChatLine.shortModel("alibaba-token-plan:qwen4-max") == "qwen4-max")
    }

    let container = CGSize(width: 900, height: 700)
    let m = CGFloat(AIPanelLayout.margin)

    @Test func floatingPanelDefaultsTopRight() {
        let f = AIPanelLayout().frame(in: container)
        #expect(f.maxX == container.width - m && f.minY == CGFloat(AIPanelLayout.topMargin))
        #expect(f.size == AIPanelLayout.defaultSize)
    }

    @Test func floatingPanelSnapsToCorners() {
        let l = AIPanelLayout()
        let s = AIPanelLayout.defaultSize
        let nearBL = CGRect(x: m + 20, y: container.height - m - s.height - 25, width: s.width, height: s.height)
        let a = l.settled(nearBL, in: container)
        #expect(a.corner == .bottomLeading && a.dx == 0 && a.dy == 0)
        #expect(a.frame(in: container).minX == m && a.frame(in: container).maxY == container.height - m)
        let free = CGRect(x: 420, y: 60 + AIPanelLayout.topMargin, width: 340, height: 300)
        var small = l; small.height = 300
        let b = small.settled(free, in: container)
        #expect(b.corner == .topTrailing && b.dy == 60 && b.dx > 40)
        #expect(b.frame(in: container) == free)
        let out = CGRect(x: -200, y: -80, width: s.width, height: s.height)
        let c = l.settled(out, in: container)
        #expect(c.corner == .topLeading && c.dx == 0 && c.dy == 0)
    }

    @Test func floatingPanelStaysOnScreenWhenTheWindowShrinks() {
        var l = AIPanelLayout(corner: .bottomLeading, dx: 300, dy: 200, width: 500, height: 600)
        for c in [CGSize(width: 900, height: 700), CGSize(width: 520, height: 420), CGSize(width: 410, height: 310)] {
            let f = l.frame(in: c)
            #expect(
                f.minX >= m && f.minY >= CGFloat(AIPanelLayout.topMargin) && f.maxX <= c.width - m
                    && f.maxY <= c.height - m, "\(c) → \(f)")
            #expect(!l.isSheet(in: c))
        }
        let big = CGSize(width: 1400, height: 1000)
        #expect(l.frame(in: big).minX == m + 300 && l.frame(in: big).maxY == big.height - m - 200)
        let tiny = CGSize(width: 360, height: 500)
        #expect(l.isSheet(in: tiny) && l.frame(in: tiny) == CGRect(origin: .zero, size: tiny).insetBy(dx: 6, dy: 6))
        l.collapsed = true
        let f = l.frame(in: big)
        #expect(f.height == CGFloat(AIPanelLayout.headerHeight) && f.maxY == big.height - m - 200)
    }

    @Test func floatingPanelResizeIsClamped() {
        let l = AIPanelLayout()
        let start = l.frame(in: container)
        let a = l.resized(from: start, by: CGSize(width: -100, height: 50), leadingHandle: true, in: container)
        let fa = a.frame(in: container)
        #expect(
            fa.maxX == start.maxX && fa.minY == start.minY && fa.width == start.width + 100
                && fa.height == start.height + 50)
        let b = l.resized(from: start, by: CGSize(width: 900, height: -900), leadingHandle: true, in: container)
        #expect(b.width == Double(AIPanelLayout.minSize.width) && b.height == Double(AIPanelLayout.minSize.height))
        let c = l.resized(from: start, by: CGSize(width: 900, height: 900), leadingHandle: false, in: container)
        let fc = c.frame(in: container)
        #expect(fc.maxX <= container.width - m && fc.maxY <= container.height - m)
    }

    @Test func floatingPanelPersistence() throws {
        let l = AIPanelLayout(corner: .bottomLeading, dx: 12, dy: 30, width: 400, height: 500, collapsed: true)
        #expect(AIPanelLayout.decode(l.encoded) == l)
        #expect(AIPanelLayout.decode("not json") == nil)
        let partial = try #require(AIPanelLayout.decode(#"{"corner":"nowhere","dx":-5,"width":380}"#))
        #expect(partial.corner == .topTrailing && partial.dx == 0 && partial.width == 380 && partial.height == 560)

        let defaults = try TempDefaults()
        defer { defaults.remove() }
        let d = try defaults.suite("aiFloat")
        #expect(AIPanelLayout.load(d) == AIPanelLayout())
        l.save(d)
        #expect(AIPanelLayout.load(d) == l)
    }

    @Test func canvasPresetTitlesAreDistinct() {
        let titles = EditorDocument.presets.map(\.title)
        #expect(Set(titles).count == titles.count)
        #expect(EditorDocument.presets.first { $0.w == 3840 }?.title == "4K UHD")
    }

    @Test func mcpHarnessSnippetsAndDefaults() {
        #expect(MCPHarness.defaultFor(backend: .codex) == .codexCLI)
        #expect(MCPHarness.defaultFor(backend: .hermes) == .hermes)
        #expect(MCPHarness.defaultFor(backend: .cli) == .claudeCode)
        #expect(MCPHarness.defaultFor(backend: .api) == .claudeCode)
        #expect(MCPHarness.defaultFor(backend: .gateway) == .claudeCode)

        #expect(MCPHarness.resolve(stored: nil, backend: .codex) == .codexCLI)
        #expect(MCPHarness.resolve(stored: "invalid", backend: .hermes) == .hermes)
        #expect(MCPHarness.resolve(stored: MCPHarness.vsCode.rawValue, backend: .codex) == .vsCode)

        let tricky = #"/Applications/My "Arc" $App/arclight"#
        #expect(
            MCPHarness.claudeCode.snippet(executable: tricky)
                == #"claude mcp add -s user arclight -- "/Applications/My \"Arc\" \$App/arclight" mcp"#)
        #expect(
            MCPHarness.codexCLI.snippet(executable: tricky)
                == #"codex mcp add arclight -- "/Applications/My \"Arc\" \$App/arclight" mcp"#)
        #expect(
            MCPHarness.hermes.snippet(executable: tricky)
                == #"hermes mcp add arclight -- "/Applications/My \"Arc\" \$App/arclight" mcp"#)
        #expect(MCPHarness.vsCode.snippet(executable: tricky).contains(#""type": "stdio""#))
        #expect(MCPHarness.vsCode.snippet(executable: tricky).contains(#""servers":"#))
        #expect(MCPHarness.vsCode.snippet(executable: tricky).contains(#"/Applications/My \"Arc\" $App/arclight"#))
        #expect(MCPHarness.cursor.snippet(executable: tricky).contains(#""mcpServers""#))
        #expect(MCPHarness.claudeDesktop.snippet(executable: tricky).contains(#""mcpServers""#))
        #expect(MCPHarness.other.snippet(executable: tricky).contains(#""mcpServers""#))
        #expect(MCPHarness.codexToml.snippet(executable: tricky).contains("[mcp_servers.arclight]"))
        #expect(
            MCPHarness.codexToml.snippet(executable: tricky).contains(
                #"command = "/Applications/My \"Arc\" $App/arclight""#))
    }
}

extension AIPanelTests {
    @Test func rowHoverAndOldPartialUsage() throws {
        let now = Date()
        var turn = ChatTurn(item: "u", backend: .hermes, model: "qwen", started: now)
        turn.finished = now.addingTimeInterval(3)
        let items = [
            ChatItem(id: "u", kind: .user, text: "go"),
            ChatItem(kind: .assistant, text: "Checking the scene"),
            ChatItem(kind: .tool, text: "scene_get"),
            ChatItem(kind: .choice, text: "Pick a style"),
        ]
        let lines = ChatLine.lines(items, turns: [turn], running: false)
        #expect(lines.dropFirst().allSatisfy { $0.turn != nil && $0.turn?.tokensPerSecond == nil })
        #expect(lines.last?.turn?.tokens.isEmpty == true)
    }

    @Test func previewsStayInProjectAssets() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let assets = root.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try Data().write(to: assets.appendingPathComponent("my art.png"))
        try Data().write(to: root.appendingPathComponent("private.png"))
        let tool = ChatItem(kind: .tool, text: "assets/my art.png\nassets/../private.png")
        #expect(ChatToolRow.previews(tool, project: root).map(\.lastPathComponent) == ["my art.png"])
    }
}
