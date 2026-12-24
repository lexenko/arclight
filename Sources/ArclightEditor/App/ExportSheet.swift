import AppKit
import ArclightCore
import SwiftUI

@Observable final class ExportJob {
    var format = ExportFormat.mp4
    var scale = 1.0
    var which = ExportSheet.Which.current
    var transparent = false
    var dest: URL?
    var progress: Double?
    var results: [URL] = []
    var outdated: String?
    var error: String?
    private let stopFlag = StopFlag()
    private(set) var running = false

    // Frame progress can reach 100% before the encoder closes, audio mixes or the output is published.
    func start() -> Bool {
        guard !running else { return false }
        running = true
        progress = 0; results = []; error = nil; stopFlag.set(false)
        return true
    }

    func finish(error: String? = nil) {
        self.error = error
        progress = error == nil ? 1 : nil
        running = false
    }

    static func verifySnapshot(at url: URL, project: Project, scenes: [Scene], all: Bool) throws {
        let disk = try ProjectStore(url: url)
        guard !scenes.isEmpty, project == disk.project, !all || disk.orderedScenes == scenes,
            scenes.allSatisfy({ disk.scenes[$0.id] == $0 })
        else { throw ModelError.invalid("The project changed. Reload the project before exporting.") }
        for scene in scenes { try SafeName.component(scene.id, what: "scene id") }
    }

    func cancel() { stopFlag.set(true) }
    var isCancelled: () -> Bool { { [stopFlag] in stopFlag.get() } }
}

final class StopFlag: @unchecked Sendable {
    private var on = false
    private let lock = NSLock()
    func set(_ v: Bool) { lock.withLock { on = v } }
    func get() -> Bool { lock.withLock { on } }
}

struct ExportSheet: View {
    let doc: EditorDocument
    @Bindable var job: ExportJob
    @Binding var isPresented: Bool
    private var format: ExportFormat {
        get { job.format }
        nonmutating set { job.format = newValue }
    }
    private var scale: Double { job.scale }
    enum Which: Hashable { case current, joined, separate }
    private var which: Which {
        if doc.scenes.isEmpty
            || (!doc.scene.isDraft && doc.scenes.count < 2
                && (job.which == .separate || !ProjectSound.plan(doc.project).enabled))
        {
            return .current
        }
        return job.which
    }
    private var allScenes: Bool { which != .current }
    private var progress: Double? { job.progress }
    private var results: [URL] { job.results }
    private var error: String? { job.error }
    private var dest: URL? { job.dest }
    private var transparent: Bool { job.transparent }

    init(doc: EditorDocument, isPresented: Binding<Bool>, which: Which? = nil) {
        self.doc = doc; job = doc.exportJob; _isPresented = isPresented
        if let which, !job.running { job.which = which }
    }

    var body: some View {
        let outDir = dest ?? doc.url.appendingPathComponent("exports")
        let running = job.running
        VStack(alignment: .leading, spacing: 16) {
            ExportParts.header(summary)
            Group {
                VStack(spacing: 6) {
                    ForEach(Self.formats, id: \.format) { f in
                        FormatCard(title: f.title, detail: f.detail, on: format == f.format) { format = f.format }
                    }
                }
                if format == .prores || format == .png {
                    ExportParts.row("Alpha") {
                        ThemedCheckbox(
                            "Transparent background (for overlaying in your video editor)", isOn: $job.transparent)
                    }
                }
                sizeRow
                if !doc.scenes.isEmpty
                    && (doc.scenes.count > 1 || ProjectSound.plan(doc.project).enabled || doc.scene.isDraft)
                {
                    scenesSection
                }
                ExportParts.folder(outDir, dest: $job.dest)
            }.disabled(running)
            if let file = job.outdated, !running {
                Label(
                    "\(file) predates changes to this project. Export again to include them.",
                    systemImage: "clock.badge.exclamationmark"
                )
                .font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
            }
            Text("Existing exports are kept. New copies get a numbered name.").font(UI.small).foregroundStyle(UI.dim)
            statusSection(running: running)
            footerBar(outDir: outDir, running: running)
        }
        .padding(20).frame(width: 540).background(UI.panel)
        .themedRoot()
        .onChange(of: job.dest, initial: true) { _, _ in doc.refreshExportStatus() }
        .onChange(of: job.format) { _, f in job.transparent = f == .prores }
    }

    private var sizeRow: some View {
        ExportParts.row("Size") {
            let scales: [Double] = [0.5, 1.0, 2.0]
            let labels = scales.map { s in "\(Int(doc.canvasSize.width * s))×\(Int(doc.canvasSize.height * s))" }
            let activeLabel = "\(Int(doc.canvasSize.width * job.scale))×\(Int(doc.canvasSize.height * job.scale))"
            SegmentedChoice(value: activeLabel, options: labels) { picked in
                if let idx = labels.firstIndex(of: picked) { job.scale = scales[idx] }
            }
        }
    }

    @ViewBuilder
    private var scenesSection: some View {
        ExportParts.row("Scenes") {
            let options: [(Which, String)] =
                doc.scenes.count == 1 && !doc.scene.isDraft
                ? [
                    (.current, "Scene only"), (.joined, "Project master"),
                ]
                : [
                    (.current, "This scene"),
                    (.joined, "All \(doc.scenes.count), joined"),
                    (.separate, "All, separate files"),
                ]
            let active = options.first { $0.0 == which }?.1
            SegmentedChoice(value: active, options: options.map(\.1)) { picked in
                if let match = options.first(where: { $0.1 == picked }) { job.which = match.0 }
            }
        }
        if doc.scene.isDraft {
            Text("This recovery draft is excluded from all-scenes exports.").font(UI.small).foregroundStyle(UI.dim)
                .padding(.leading, 68)
        }
        if ProjectSound.plan(doc.project).enabled && format != .png {
            let scope = ProjectSound.plan(doc.project).soundtrack.isEmpty ? "Audio tails" : "Project soundtrack"
            Text(which == .joined ? "\(scope) enabled." : "\(scope) excluded. Choose the project master to include it.")
                .font(UI.small).foregroundStyle(UI.dim).padding(.leading, 68)
        }
        if which == .joined && doc.scenes.count > 1 {
            Text(
                "One file: " + doc.scenes.map { $0.name ?? $0.id }.joined(separator: " → ")
                    + ". Drag scenes in the Scenes list to change the order."
            )
            .font(UI.small).foregroundStyle(UI.dim).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 68)
        }
    }

    @ViewBuilder
    private func statusSection(running: Bool) -> some View {
        if let progress {
            HStack(spacing: 8) {
                if running { ProgressView().controlSize(.small).scaleEffect(0.7) }
                ProgressView(value: progress).tint(UI.accent)
                Text("\(Int(progress * 100))%").font(UI.monoSmall).foregroundStyle(UI.dim).frame(width: 36)
            }
        }
        if running && progress == 1 { Text("Finishing export…").font(UI.small).foregroundStyle(UI.dim) }
        if let error { Text(error).font(UI.small).foregroundStyle(UI.danger).textSelection(.enabled) }
        if !results.isEmpty {
            ExportParts.results(count: results.count) {
                ForEach(results, id: \.self) { u in
                    Text(u.lastPathComponent).font(UI.monoSmall).foregroundStyle(UI.text)
                }
            }
        }
    }

    private func footerBar(outDir: URL, running: Bool) -> some View {
        HStack {
            if !results.isEmpty {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(results) }.buttonStyle(
                    PillButtonStyle())
            }
            Spacer()
            if running {
                Button("Cancel Export") { job.cancel() }.buttonStyle(PillButtonStyle())
                    .help("Stop the export; the unfinished file is removed")
            }
            Button(running ? "Hide" : "Close") { isPresented = false }.buttonStyle(PillButtonStyle())
                .keyboardShortcut(.cancelAction)
                .help(running ? "Keeps exporting — click “Exporting…” in the top bar to come back here" : "")
            Button("Save current frame as PNG") { still(outDir) }.buttonStyle(PillButtonStyle())
                .help(
                    "Writes the frame at the playhead (\(String(format: "%.2f", doc.viewTime))s) as one PNG — e.g. for a thumbnail"
                )
                .disabled(running || doc.isEmptyWorkspace)
            Button("Export") { run(outDir) }.buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(
                .defaultAction
            )
            .disabled(running || doc.isEmptyWorkspace)
        }
    }

    static func fileName(_ s: Scene, at i: Int, of n: Int) -> String {
        guard n > 1 else { return s.id }
        let digits = String(n).count
        return String(repeating: "0", count: max(0, max(2, digits) - String(i + 1).count)) + "\(i + 1) \(s.id)"
    }

    private static let formats: [(format: ExportFormat, title: String, detail: String)] = [
        (.mp4, "MP4 · H.264", "Plays everywhere: web, social, slides. Best default."),
        (.hevc, "HEVC · H.265", "Same quality at about half the file size; recent devices only."),
        (.prores, "ProRes 4444", "Large, lossless-quality master with transparency, for video editors."),
        (.png, "PNG sequence", "One image per frame (optionally transparent), for compositing tools."),
    ]

    private var summary: String {
        let scenes = allScenes ? doc.scenes : [doc.scene]
        guard let first = scenes.first, !doc.isEmptyWorkspace else { return "No scene to export" }
        let fps = first.fps ?? doc.project.fps
        let rates = scenes.map { which == .joined ? fps : ($0.fps ?? doc.project.fps) }
        guard rates.allSatisfy({ $0 > 0 && $0 <= SafeNumber.maxFPS }),
            scenes.allSatisfy({ $0.duration >= 0 && $0.duration <= SafeNumber.maxDuration })
        else { return "Check the project’s frame rate and scene durations." }
        let counts = zip(scenes, rates).map { max(1, Int(($0.duration * $1).rounded(.up))) }
        let seconds = zip(counts, rates).reduce(0.0) { $0 + Double($1.0) / $1.1 }
        let rate = Set(rates).count > 1 ? "mixed fps" : "\(fmt(fps)) fps"
        let what =
            which == .joined ? "Project master" : allScenes ? "\(scenes.count) scenes" : "“\(first.name ?? first.id)”"
        let sound =
            scenes.contains { !$0.audibleClips.isEmpty }
            || (which == .joined && !ProjectSound.plan(doc.project).soundtrack.isEmpty)
        return "\(what) · \(fmt((seconds * 100).rounded() / 100)) s · \(counts.reduce(0,+)) frames at \(rate)"
            + (sound && format != .png ? " · with audio" : "")
    }

    private func still(_ dir: URL) {
        guard !doc.isEmptyWorkspace, doc.saveNow().succeeded, job.start() else { return }
        let scene = doc.scene, project = doc.project, assets = doc.assets, t = doc.viewTime, sc = scale,
            alpha = transparent && format != .mp4
        let job = job, stop = job.isCancelled, root = doc.url
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try ExportJob.verifySnapshot(at: root, project: project, scenes: [scene], all: false)
                let ex = Exporter(renderer: try Renderer(), collisionPolicy: .keepBoth)
                ex.isCancelled = stop
                let u = try ex.exportStill(
                    scene: scene, project: project, assets: assets, time: t,
                    to: dir.appendingPathComponent("\(scene.id)@\(String(format: "%.2f", t))s.png"), scale: sc,
                    transparent: alpha)
                DispatchQueue.main.async {
                    job.results = [u]; job.finish()
                }
            } catch is CancellationError {
                DispatchQueue.main.async { job.finish(error: "Export cancelled.") }
            } catch { DispatchQueue.main.async { job.finish(error: "\(error)") } }
        }
    }

    private func run(_ dir: URL) {
        guard !doc.isEmptyWorkspace, doc.saveNow().succeeded, job.start() else { return }
        let scenes = allScenes ? doc.scenes : [doc.scene]
        let project = doc.project, assets = doc.assets, joined = which == .joined
        let format = self.format, root = doc.url, all = allScenes
        let joinedName = Exporter.joinedName(project.name)
        var o = ExportOptions(); o.format = format; o.scale = scale
        if format == .prores || format == .png { o.transparent = transparent }
        let options = o
        doc.busy = "Exporting…"
        let d = doc, job = job, stop = job.isCancelled
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try ExportJob.verifySnapshot(at: root, project: project, scenes: scenes, all: all)
                let ex = Exporter(renderer: try Renderer(), collisionPolicy: .keepBoth)
                ex.isCancelled = stop
                if joined {
                    let r = try ex.export(
                        scenes: scenes, project: project, assets: assets,
                        to: dir.appendingPathComponent("\(joinedName).\(format.ext)"), options: options
                    ) { f, n in
                        if f % 5 == 0 || f == n {
                            let p = Double(f) / Double(n)
                            DispatchQueue.main.async {
                                job.progress = p; d.busy = "Exporting \(Int(p * 100))%"
                            }
                        }
                    }
                    DispatchQueue.main.async { job.results.append(r.url) }
                }
                for (i, s) in (joined ? [] : scenes).enumerated() {
                    if stop() { throw CancellationError() }
                    let r = try ex.export(
                        scene: s, project: project, assets: assets,
                        to: dir.appendingPathComponent("\(Self.fileName(s, at: i, of: scenes.count)).\(format.ext)"),
                        options: options
                    ) { f, n in
                        if f % 5 == 0 || f == n {
                            let p = (Double(i) + Double(f) / Double(n)) / Double(scenes.count)
                            DispatchQueue.main.async {
                                job.progress = p; d.busy = "Exporting \(Int(p * 100))%"
                            }
                        }
                    }
                    DispatchQueue.main.async { job.results.append(r.url) }
                }
                DispatchQueue.main.async {
                    job.finish(); d.refreshExportStatus(); d.busy = nil; d.flash("Export finished")
                }
            } catch is CancellationError {
                DispatchQueue.main.async {
                    job.finish(error: "Export cancelled."); d.busy = nil; d.flash("Export cancelled")
                }
            } catch {
                DispatchQueue.main.async {
                    job.finish(error: "\(error)"); d.busy = nil
                }
            }
        }
    }
}

struct FormatCard: View {
    let title: String
    let detail: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 13))
                    .foregroundStyle(on ? UI.accent : UI.faint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                    Text(detail).font(UI.small).foregroundStyle(UI.dim)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? UI.selected : (hover ? UI.hover : UI.raised)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? UI.accent.opacity(0.6) : UI.border, lineWidth: 1))
            .hitArea()
        }
        .buttonStyle(.plain).onHover { hover = $0 }.cursor(.pointingHand)
    }
}

enum ExportParts {
    static func header(_ summary: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Export").font(.system(size: 15, weight: .semibold)).foregroundStyle(UI.text)
            Text(summary).font(UI.small).foregroundStyle(UI.dim)
        }
    }

    static func row<C: View>(_ label: String, width: CGFloat = 60, @ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .center) {
            Text(label).font(UI.small).foregroundStyle(UI.label2).frame(width: width, alignment: .leading)
            c()
        }
    }

    static func folder(_ dir: URL, width: CGFloat = 60, dest: Binding<URL?>) -> some View {
        row("Folder", width: width) {
            HStack {
                Text(dir.tildePath).font(UI.monoSmall).foregroundStyle(UI.label2).lineLimit(1).truncationMode(.head)
                Spacer()
                Button("Change…") { if let u = FilePicker.folder(canCreate: true) { dest.wrappedValue = u } }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }

    static func results<C: View>(count: Int, @ViewBuilder _ c: () -> C) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) { c() }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: min(CGFloat(count) * 17, 140))
    }
}
