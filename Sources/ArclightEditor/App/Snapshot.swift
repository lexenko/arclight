import AppKit
import ArclightCore
import SwiftUI

public enum EditorSnapshot {
    public struct Options {
        public var project: String
        public var out: String
        public var time: Double?
        public var endTime: Double?
        public var frames: Int?
        public var select: String?
        public var tab: String?
        public var panel: String?
        public var width = 1600
        public var height = 1000
        public var setup: String?
        public var theme: String?
        public init(project: String, out: String) { self.project = project; self.out = out }
    }

    public static func run(_ o: Options) -> Int32 {
        Offscreen.startApp()
        var openAI = false, aiLayout = "", aiFloating = false
        UserDefaults.standard.setVolatileDomain(
            volatile(theme: o.theme, aiOpen: false), forName: UserDefaults.argumentDomain)
        AppTheme.apply(AppTheme.stored)
        let doc: EditorDocument
        do { doc = try Offscreen.openDocument(o.project) } catch {
            FileHandle.standardError.write("cannot open project: \(error)\n".data(using: .utf8)!)
            return 1
        }
        if o.panel == "cut" {
            doc.renderer.draft = false
            // Two takes of the same duration need the same timeline scale, even
            // when their layers contain different keys beyond the end of the cut.
            doc.tlVisible = max(1 / doc.fps, doc.scene.duration * 1.045)
            doc.tlOffset = 0
        }
        if let t = o.time { doc.time = t }
        if o.tab == "project" { doc.showProject(); if let t = o.time { doc.overview?.seek(t) } }
        if let s = o.select {
            if s.hasPrefix("sound:") { doc.selectedSound = String(s.dropFirst(6)) } else { doc.selection = s }
        }
        if let tab = o.tab { if ["ai", "activity"].contains(tab) { openAI = true } else { doc.leftTab = tab } }
        applySetup(o.setup, doc: doc, openAI: &openAI, layout: &aiLayout, floating: &aiFloating)
        if let setup = o.setup,
            setup.split(separator: ",").contains(where: { $0 == "moment-before" || $0 == "moment-proposed" }),
            !doc.moment.reviewing
        {
            FileHandle.standardError.write(Data("No eligible selection for a Moment preview.\n".utf8))
            return 1
        }
        UserDefaults.standard.setVolatileDomain(
            volatile(theme: o.theme, aiOpen: openAI, layout: aiLayout, floating: aiFloating),
            forName: UserDefaults.argumentDomain)

        let size = NSSize(width: o.width, height: o.height)
        let w = Offscreen.window(size)
        let host = Offscreen.host(rootView(o, doc: doc), in: w)
        AppTheme.style(w)
        w.orderFrontRegardless()
        Offscreen.pump(1.2, step: 0.05) { host.layoutSubtreeIfNeeded() }
        if o.panel == "cut", let end = o.endTime {
            guard let frames = o.frames, (2...120).contains(frames), let start = o.time,
                start >= 0, start < doc.scene.duration, end >= 0, end < doc.scene.duration
            else { return 1 }
            defer { w.orderOut(nil) }
            do {
                try EditorClip.write(to: URL(fileURLWithPath: o.out), frames: frames, start: start, end: end) { time in
                    doc.time = time
                    Offscreen.pump(0.024) { host.layoutSubtreeIfNeeded() }
                    return Offscreen.capture(host, in: w, size: size, doc: doc, time: time)
                }
                return 0
            } catch { return 1 }
        }
        if doc.moment.reviewing {
            let deadline = Date().addingTimeInterval(45)
            while doc.soundStudio.comparison.preparing, Date() < deadline {
                Offscreen.pump(0.05) { host.layoutSubtreeIfNeeded() }
            }
            guard doc.momentReady else { return 1 }
        }
        let drawing = Offscreen.settledDrawing(host)

        guard let image = Offscreen.capture(host, in: w, size: size, doc: doc, time: doc.viewTime, drawing: drawing)
        else { return 1 }
        w.orderOut(nil)
        guard let png = Offscreen.png(image) else { return 1 }
        do { try png.write(to: URL(fileURLWithPath: o.out)) } catch { return 1 }
        print(o.out)
        return 0
    }

    private static func rootView(_ o: Options, doc: EditorDocument) -> AnyView {
        switch o.panel {
        case "visualstyle": return AnyView(VisualStyleEditor(doc: doc, close: {}).background(UI.panel))
        case "script": return AnyView(ProjectScriptEditor(project: doc.url, scenes: doc.scenes, close: {}))
        case "tutorial": return AnyView(ReleaseGuide(news: false, close: {}, step: Int(o.tab ?? "") ?? 0))
        case "news": return AnyView(ReleaseGuide(news: true, close: {}))
        case "settings": return AnyView(SettingsView(doc: doc, initialTab: o.tab))
        case "chats":
            return AnyView(ChatWindowView(doc: doc, chats: doc.chats).frame(width: CGFloat(o.width)))
        case "chat":
            return AnyView(ChatView(doc: doc, chat: doc.chat).frame(width: CGFloat(o.width)).background(UI.panel))
        case "choiceviewer":
            guard let c = doc.chat.transcript.items.last(where: { $0.kind == .choice })?.choice else {
                return AnyView(Text("No choice in this project's chat"))
            }
            let i = c.options.firstIndex { $0.id == o.select } ?? 0
            return AnyView(
                ChoiceViewer(
                    doc: doc, chat: doc.chat, frames: ChoiceFrames(), choice: c,
                    picked: .constant(o.select.map { [$0] } ?? []),
                    comment: .constant(""), waiting: true, index: i, toggle: { _ in }, confirm: {}))
        case "export" where doc.isThumbnail: return AnyView(StillExportSheet(doc: doc, isPresented: .constant(true)))
        case "export":
            return AnyView(
                ExportSheet(doc: doc, isPresented: .constant(true), which: o.select == "joined" ? .joined : .current))
        case "installhelp": return AnyView(InstallHelpView(close: {}))
        case "shortcuts": return AnyView(ShortcutsSheet(isPresented: .constant(true)))
        case "inspector": return AnyView(InspectorView(doc: doc).frame(width: CGFloat(o.width)))
        case "themepopover": return AnyView(ThemePopoverSnapshot(doc: doc))
        case "sound-direction": return AnyView(SoundDirectionEditor(doc: doc, close: {}))
        case "cut":
            return AnyView(
                VStack(spacing: 0) {
                    ViewportView(doc: doc)
                    Hairline()
                    TimelineView(doc: doc).frame(height: 252)
                })
        case "timeline": return AnyView(TimelineView(doc: doc))
        case "newproject": return AnyView(NewProjectView(create: { _ in }, cancel: {}))
        case "welcome": return AnyView(WelcomeView(open: {}, new: {}, openURL: { _ in }))
        case "templates": return AnyView(TemplateGallery(doc: doc, mode: .newScene, close: {}, initial: o.select))
        case "inserttemplate": return AnyView(TemplateGallery(doc: doc, mode: .insert, close: {}))
        case "savetemplate": return AnyView(SaveTemplateSheet(doc: doc, scene: doc.scene, close: {}))
        default: return AnyView(EditorView(doc: doc))
        }
    }

    static func volatile(theme: String?, aiOpen: Bool, layout: String = "", floating: Bool = false) -> [String: Any] {
        var d: [String: Any] = [Pref.aiPanel: aiOpen, Pref.aiFloat: layout, Pref.aiFloating: floating]
        if let theme { d[Pref.theme] = theme }
        return d
    }

    static func applySetup(
        _ setup: String?, doc: EditorDocument, openAI: inout Bool, layout: inout String, floating: inout Bool
    ) {
        let items = (setup ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        var fakes: [AgentPresence] = []
        let clients = ["claude-code", "cursor-vscode", "codex-mcp-client", "windsurf"]
        func agent(_ i: Int, _ state: String) -> AgentPresence {
            let now = Date()
            let project = i == 0 ? Presence.key(doc.url) : "/Volumes/Projects/Launch.arclight"
            var a = AgentPresence(
                pid: Int32(90000 + i), client: clients[i % clients.count], clientVersion: i == 0 ? "2.1.4" : nil,
                started: now.addingTimeInterval(-Double(300 + 600 * i)), project: project)
            a.begin("scene_apply", writes: true)
            a.end(
                summary: "set stat (size, color); add crowd", wrote: true, ok: true, project: project,
                at: now.addingTimeInterval(-42))
            switch state {
            case "editing": a.begin("scene_apply", writes: true)
            case "reading": a.begin("render_frames", writes: false)
            default: break
            }
            return a
        }
        let heights = ["rowH": Pref.layerRowHeight, "audioH": Pref.audioLaneHeight, "soundsH": Pref.soundsLaneHeight]
        for it in items {
            let kv = it.split(separator: ":").map(String.init)
            if kv.count == 2, let key = heights[kv[0]], let v = Double(kv[1]) {
                Pref.store.set(v, forKey: key)
            } else if it.hasPrefix("switching:"), let ws = EditorMode(rawValue: String(it.dropFirst(10))) {
                doc.switching = ws
            } else if it == "sound-studio" {
                doc.setSoundStudioActive(true, framing: .keep)
            } else if it == "performance", let key = doc.soundClipKey(forSelection: doc.selectedSound),
                let p = doc.soundStemLayout().placement(for: key)
            {
                doc.openPerformance(p)
            } else if it == "tracks-large" {
                doc.soundStudio.tallTimeline = true
            } else if it == "tracks-folded" {
                doc.soundStudio.expandedStems.removeAll()
            } else if it == "track", let key = doc.soundClipKey(forSelection: doc.selectedSound),
                let p = doc.soundStemLayout().placement(for: key)
            {
                doc.inspectStudioClip(p)
            } else if ["moment", "moment-before", "moment-proposed"].contains(it) {
                // Use the real in-memory review path. No submission or Apply in snapshot mode.
                doc.openMoment()
                if it != "moment" {
                    let audio = doc.momentScope().kind.isSound
                    doc.previewMoment(audio ? "gainDB" : "scale", value: audio ? -3 : 112)
                    if it == "moment-before" { doc.auditionMoment(.a) }
                }
            } else if kv.count == 3, kv.first == "passage", let start = Double(kv[1]), let end = Double(kv[2]),
                start.isFinite, end.isFinite, end > start
            {
                doc.setSoundRange(from: start, to: end)
            } else if it == "ai" {
                openAI = true
            } else if it.hasPrefix("ai:") {
                openAI = true
                floating = true
                var l = AIPanelLayout()
                let arg = String(it.dropFirst(3))
                if arg == "collapsed" {
                    l.collapsed = true
                } else if let c = AIPanelLayout.Corner(rawValue: arg) {
                    l.corner = c
                }
                layout = l.encoded
            } else if it == "agent" || it.hasPrefix("agent:") {
                fakes = [agent(0, String(it.dropFirst(6)))]
            } else if it.hasPrefix("agents:"), let n = Int(it.dropFirst(7)) {
                fakes = (0..<max(0, n)).map { agent($0, "") }
            } else if it.hasPrefix("zoom:"), let f = Double(it.dropFirst(5)) {
                doc.zoomTimeline(by: f)
            } else if it == "board" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { doc.postBoard(.fitAll) }
            } else if it.hasPrefix("tool:"), let t = ThumbnailTool(rawValue: String(it.dropFirst(5))) {
                doc.tool = t
            } else if it.hasPrefix("prompt:"), let k = AIPromptKind(rawValue: String(it.dropFirst(7))) {
                if doc.workspace != .thumbnail { doc.setWorkspace(.thumbnail) }
                doc.aiPrompt = k
            }
        }
        AgentMonitor.shared.fake(fakes)
    }
}
