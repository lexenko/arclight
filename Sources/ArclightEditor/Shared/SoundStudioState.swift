import ArclightCore
import Foundation
import Observation

/// Stable session identity for a sound clip in Sound Studio, including the scene's reference audio
/// and legacy extra clips that may lack an ID or share a duplicate ID.
enum SoundClipKey: Hashable, Equatable, Sendable {
    case reference
    case sound(id: String)
    case legacy(index: Int, src: String)

    var selectionId: String? {
        switch self {
        case .reference: return EditorDocument.sceneAudioId
        case .sound(let id): return id
        case .legacy: return nil
        }
    }

    var stableSortKey: String {
        switch self {
        case .reference: return "0:@audio"
        case .sound(let id): return "1:\(id)"
        case .legacy(let index, let src): return "2:\(index):\(src)"
        }
    }
}

/// Half-open `[startFrame, endFrameExclusive)` AI timeline range stored in exact frames + scene fps.
struct SoundTimelineRange: Equatable, Hashable, Sendable {
    var startFrame: Int
    var endFrameExclusive: Int
    var fps: Double

    init(startFrame: Int, endFrameExclusive: Int, fps: Double) {
        let safeFPS = fps > 0 && fps.isFinite ? fps : 30
        self.startFrame = max(0, startFrame)
        self.endFrameExclusive = max(self.startFrame + 1, endFrameExclusive)
        self.fps = safeFPS
    }

    var startSeconds: Double { Double(startFrame) / fps }
    var endSeconds: Double { Double(endFrameExclusive) / fps }
    var durationSeconds: Double { max(0, endSeconds - startSeconds) }
    var closedRange: ClosedRange<Double> { startSeconds...endSeconds }
}

extension SoundTimelineRange {
    /// Include every sample even when a clip starts or ends between frames.
    static func enclosing(_ clip: AudioClip, fps: Double, duration: Double) -> SoundTimelineRange {
        let rate = fps > 0 && fps.isFinite ? fps : 30
        let maxFrame = max(1, Int((duration * rate).rounded()))
        let start = min(maxFrame - 1, Int((clip.audibleStart * rate).rounded(.down)))
        let end = min(maxFrame, Int((clip.audibleEnd * rate).rounded(.up)))
        return SoundTimelineRange(startFrame: start, endFrameExclusive: end, fps: rate)
    }
}

/// Dedicated observable for live stereo output metering so 20 Hz updates never invalidate
/// the timeline, canvas, or AI chat views.
@Observable final class SoundStudioMeter {
    enum Status: Equatable, Sendable {
        case playing
        case paused
        case preparing
        case muted
        case noAudibleClips
        case estimated

        var label: String {
            switch self {
            case .playing: return "Live"
            case .paused: return "Paused"
            case .preparing: return "Preparing audio"
            case .muted: return "Monitor muted"
            case .noAudibleClips: return "No audible clips"
            case .estimated: return "Estimated output"
            }
        }
    }

    var leftDB: Double = -60
    var rightDB: Double = -60
    var peakHoldLeftDB: Double = -60
    var peakHoldRightDB: Double = -60
    var clipped: Bool = false
    var status: Status = .paused
    @ObservationIgnored private var holdDecayTick = 0

    func reset(status: Status = .paused) {
        leftDB = -60
        rightDB = -60
        peakHoldLeftDB = -60
        peakHoldRightDB = -60
        clipped = false
        self.status = status
        holdDecayTick = 0
    }

    func update(leftDB l: Double, rightDB r: Double, peakLeft: Double, peakRight: Double, status: Status) {
        let clampedL = max(-60, min(6, l.isFinite ? l : -60))
        let clampedR = max(-60, min(6, r.isFinite ? r : -60))
        let clampedPL = max(-60, min(6, peakLeft.isFinite ? peakLeft : clampedL))
        let clampedPR = max(-60, min(6, peakRight.isFinite ? peakRight : clampedR))

        leftDB = clampedL
        rightDB = clampedR
        if clampedPL >= peakHoldLeftDB {
            peakHoldLeftDB = clampedPL
            holdDecayTick = 0
        }
        if clampedPR >= peakHoldRightDB {
            peakHoldRightDB = clampedPR
            holdDecayTick = 0
        }
        holdDecayTick += 1
        if holdDecayTick > 24 {
            peakHoldLeftDB = max(clampedPL, peakHoldLeftDB - 1.5)
            peakHoldRightDB = max(clampedPR, peakHoldRightDB - 1.5)
        }
        if clampedPL >= -0.1 || clampedPR >= -0.1 {
            clipped = true
        }
        self.status = status
    }

    func clearClip() {
        clipped = false
    }
}

enum SoundComparisonSide: String, CaseIterable, Hashable, Identifiable, Sendable {
    case a
    case b
    var id: String { rawValue }
    var title: String { self == .a ? "A" : "B" }
}

@Observable final class SoundComparisonState {
    var active = false
    var side: SoundComparisonSide = .b
    var baselineScene: Scene?
    var baselineLabel = "Snapshot A"
    var candidateScene: Scene?
    var candidateLabel: String?
    var window: ClosedRange<Double>?
    var isWindowPreview = false
    var preparing = false
    var originalLevels = false
    var match: SoundCompareMix.MatchResult?
    var error: String?

    var hasBaseline: Bool { baselineScene != nil }

    func reset() {
        active = false
        side = .b
        baselineScene = nil
        baselineLabel = "Snapshot A"
        candidateScene = nil
        candidateLabel = nil
        window = nil
        isWindowPreview = false
        preparing = false
        originalLevels = false
        match = nil
        error = nil
    }
}

@Observable final class SoundStudioState {
    var browserTab: StudioBrowserTab = .clips
    var active = false
    var soloStem: SoundStemRole?
    var focusedStem: SoundStemRole?
    var expandedStems: Set<SoundStemRole> = []
    private var hasTrackLayout = false
    var showEmptyStems = false
    var revealRole: SoundStemRole?
    var revealClip: SoundClipKey?
    var tallTimeline = false
    var performance: PhraseFocus?
    var printing: UUID?
    var rangeStartFrame: Int?
    var rangeEndFrameExclusive: Int?
    var rangeFPS: Double = 30
    var inspectorTab: StudioInspectorTab = .mix
    var savedMotionView: (offset: Double, span: Double)?
    var showsAutomation = false
    var comparison = SoundComparisonState()
    let meter = SoundStudioMeter()
    @ObservationIgnored var comparisonController: SoundStudioComparison?

    var range: SoundTimelineRange? {
        guard let lo = rangeStartFrame, let hi = rangeEndFrameExclusive, hi > lo else { return nil }
        return SoundTimelineRange(startFrame: lo, endFrameExclusive: hi, fps: rangeFPS)
    }

    /// Open a single group or a handful of tracks. For a larger arrangement,
    /// keep every group in view until the editor picks a track or opens a group.
    /// Never refold tracks in response to an edit, resize or workspace switch.
    func prepareTracks(count: Int, groups: Set<SoundStemRole>, selection: SoundClipKey?, role: SoundStemRole?) {
        guard !hasTrackLayout else { return }
        hasTrackLayout = true
        expandedStems = count <= 5 || groups.count == 1 ? groups : []
        if let selection, let role {
            expandedStems.insert(role)
            revealClip = selection
        }
    }

    func resetTransient() {
        soloStem = nil
        focusedStem = nil
        performance = nil
        printing = nil
        revealRole = nil
        revealClip = nil
        rangeStartFrame = nil
        rangeEndFrameExclusive = nil
        hasTrackLayout = false
        expandedStems.removeAll()
        savedMotionView = nil
        inspectorTab = .mix
        comparisonController?.stop()
        comparison.reset()
        meter.reset()
    }
}
