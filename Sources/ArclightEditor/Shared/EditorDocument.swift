import ArclightCore
import Foundation
import Observation
import QuartzCore

@Observable final class EditorDocument {
    static var recordRecents = true

    let store: ProjectStore
    let renderer: Renderer

    var project: Project
    var scene: Scene
    var workspace: Workspace = .motion
    var switching: Workspace?
    var target: EditTarget = .none
    var tool: ThumbnailTool = .move
    var marquee: CGRect?
    var aiPrompt: AIPromptKind?
    var selection: String? {
        didSet {
            if selection != oldValue { stateChanged() }
            if selection != nil, selectedSound != nil { selectedSound = nil }
        }
    }
    var time: Double {
        get { access(keyPath: \.time); return _time }
        set {
            if ticking { _time = newValue } else { withMutation(keyPath: \.time) { _time = newValue } }
            if clock.time != newValue { clock.time = newValue }
            if !playing { playTime = newValue }
            if !ticking { stateChanged() }
        }
    }
    @ObservationIgnored private var _time: Double = 0
    @ObservationIgnored var ticking = false
    let clock = PlayClock()
    var playing = false {
        didSet {
            FileStamp.hold = playing
            if playing { lastTick = CACurrentMediaTime(); playTime = time } else { rate = 1 }
        }
    }
    var rate: Double = 1
    var toast: String?
    var tlVisible: Double = 10
    var tlOffset: Double = 0
    var snapping = Pref.storedSnapping()
    var loopEnabled = true
    var workArea: ClosedRange<Double>?
    var cinema = false
    var viewerOnly = false
    var busy: String?
    var selectedSound: String?
    static let sceneAudioId = "@audio"
    let exportJob = ExportJob()
    @ObservationIgnored var onCinemaChange: ((Bool) -> Void)?

    var activity: [ActivityEntry] = []
    var flashIds: Set<String> = []
    var multiSelection: Set<String> = []
    var soloIds: Set<String> = []
    var leftTab = "scenes"
    @ObservationIgnored var existingChats: ChatStore?
    var chats: ChatStore {
        if let existingChats { return existingChats }
        let s = ChatStore(project: url)
        s.note = { [weak self] in self?.chatNote() }
        s.checkpoint = { [weak self] in self?.chatCheckpoint() ?? [:] }
        s.revert = { [weak self] in self?.revertChat(to: $0) ?? [] }
        s.frame = { [weak self] in self?.chatFrame() }
        existingChats = s
        return s
    }
    var chat: ChatController { chats.active }
    let laneMemo = LaneMemo()
    @ObservationIgnored var chatWindow: ChatWindowController?

    var selectedIds: Set<String> { multiSelection.union(selection.map { [$0] } ?? []) }

    @ObservationIgnored var playTime: Double = 0

    @ObservationIgnored var lastTick: CFTimeInterval = 0
    @ObservationIgnored var lastPublish: CFTimeInterval = 0
    var undoStack: [Scene] = []
    var redoStack: [Scene] = []
    let themeHistory = ThemeHistory()
    var libraryVersion = 0
    var assetImportCount = 0
    @ObservationIgnored var inGesture = false
    var saveFailure: String?
    var reloadFailure: String?
    @ObservationIgnored var syncedScene: Scene
    @ObservationIgnored var nextScan = Date.distantPast
    @ObservationIgnored var retryReload = Date.distantPast
    @ObservationIgnored var directoryStamps: [Date?] = []
    @ObservationIgnored var baseRev: Int
    @ObservationIgnored var savePending: DispatchWorkItem?
    @ObservationIgnored var stamps: [String: Date] = [:]
    @ObservationIgnored var stateWork: DispatchWorkItem?
    @ObservationIgnored var activityStamp: Date?
    @ObservationIgnored var activityOffset: UInt64 = 0
    @ObservationIgnored var zoomTween: Timer?
    @ObservationIgnored var lastScrubPublish: CFTimeInterval = 0
    @ObservationIgnored var scrubPublish: DispatchWorkItem?
    @ObservationIgnored var redrawViewer: () -> Void = {}
    @ObservationIgnored var lastTargets: [Workspace: EditTarget] = [:]

    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var gestureRecorded = false

    var url: URL { store.url }
    var assets: URL { store.assetsURL }
    var fps: Double { scene.fps ?? project.fps }
    var canvasSize: CGSize { let (w, h) = project.size(for: scene); return CGSize(width: w, height: h) }

    init(url: URL) throws {
        let st = try ProjectStore(url: url)
        var ws: Workspace =
            Workspace(rawValue: st.project.workspace ?? "")
            ?? (st.orderedScenes.isEmpty && !st.orderedThumbnails.isEmpty ? .thumbnail : .motion)
        if !Pref.thumbnailsEnabled && !st.orderedScenes.isEmpty { ws = .motion }
        if ws == .motion && st.orderedScenes.isEmpty {
            var s = Scene(id: "scene-1", duration: 5)
            s.name = "Scene 1"
            try st.save(scene: s, summary: "create")
        }
        if ws == .thumbnail && st.orderedThumbnails.isEmpty {
            try st.save(thumbnail: EditorDocument.starterThumbnail(id: "thumbnail-1"), summary: "create")
        }
        store = st
        renderer = try Renderer()
        renderer.draft = true
        project = st.project
        workspace = ws
        let (first, tgt, rev) = EditorDocument.initialTarget(ws, store: st)
        syncedScene = first
        scene = first
        target = tgt
        baseRev = rev
        project = effectiveProject()
        stamps = fileStamps()
        tlVisible = fitSpan()
        refreshActivity(force: true)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.poll(scheduled: true)
        }
        if EditorDocument.recordRecents { Recents.add(url) }
    }

    deinit { pollTimer?.invalidate() }

    func edit(grow: Bool = true, _ change: (inout Scene) -> Void) {
        var s = scene
        change(&s)
        if grow, let d = SceneExtent.grownDuration(before: scene, after: s, fps: fps) {
            s.duration = d
            flash("Scene extended to \(fmt((d * 100).rounded() / 100)) s to include it — drag END to change")
        }
        guard s != scene else { return }
        if !inGesture || !gestureRecorded {
            undoStack.append(scene)
            if undoStack.count > 200 { undoStack.removeFirst() }
            redoStack.removeAll()
            if inGesture { gestureRecorded = true }
        }
        scene = s
        scheduleSave()
    }

    func apply(_ ops: [JSONValue]) {
        do {
            let r = try SceneOps.apply(ops, to: scene)
            edit { $0 = r.scene }
        } catch { flash("\(error)") }
    }

    func beginGesture() { inGesture = true; gestureRecorded = false }
    func endGesture() { inGesture = false; gestureRecorded = false; saveNow() }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(scene); scene = prev; scheduleSave()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(scene); scene = next; scheduleSave()
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func set(_ id: String, _ prop: String, _ value: JSONValue) {
        let local = time - (scene.node(id)?.start ?? 0)
        edit { SceneOps.setProp(&$0, id: id, prop: prop, value: value, localTime: local) }
    }

    func setRaw(_ id: String, _ prop: String, _ p: Prop?) {
        edit { s in
            guard let i = s.nodes.firstIndex(where: { $0.id == id }) else { return }
            s.nodes[i].props[prop] = p
        }
    }

    func evaluate(at t: Double? = nil) -> [EvalNode] {
        renderer.evaluator.variant = project.activeVariant
        renderer.evaluator.theme = scene.theme(over: project.theme)
        return renderer.evaluator.evaluate(scene, T: t ?? viewTime)
    }

    func flash(_ msg: String) {
        toast = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.toast == msg { self?.toast = nil }
        }
    }
}

@Observable final class PlayClock {
    var time: Double = 0
}
