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

/// Retains stable slot assignments per stem role so clips never jump rows during moves,
/// trims, gain edits, intensity changes, or asynchronous peak arrivals.
final class SoundStemSlotCache {
    private var sceneId: String = ""
    private var slotsByRole: [SoundStemRole: [SoundClipKey: Int]] = [:]

    func clear() {
        sceneId = ""
        slotsByRole.removeAll()
    }

    func ensureScene(_ id: String) {
        if sceneId != id {
            sceneId = id
            slotsByRole.removeAll()
        }
    }

    func slot(for key: SoundClipKey, in role: SoundStemRole) -> Int? {
        slotsByRole[role]?[key]
    }

    func setSlot(_ slot: Int, for key: SoundClipKey, in role: SoundStemRole) {
        slotsByRole[role, default: [:]][key] = slot
    }

    func transfer(from oldKey: SoundClipKey, to newKey: SoundClipKey) {
        for role in SoundStemRole.ordered {
            if let existing = slotsByRole[role]?.removeValue(forKey: oldKey) {
                slotsByRole[role, default: [:]][newKey] = existing
            }
        }
    }

    func remove(_ key: SoundClipKey, except role: SoundStemRole? = nil) {
        for r in SoundStemRole.ordered where r != role {
            slotsByRole[r]?.removeValue(forKey: key)
        }
    }

    func prune(validKeysByRole: [SoundStemRole: Set<SoundClipKey>]) {
        for role in SoundStemRole.ordered {
            let valid = validKeysByRole[role] ?? []
            if var map = slotsByRole[role] {
                map = map.filter { valid.contains($0.key) }
                slotsByRole[role] = map
            }
        }
    }
}

@Observable final class SoundStudioState {
    var browserTab: StudioBrowserTab = .clips
    var active = false
    var soloStem: SoundStemRole?
    var focusedStem: SoundStemRole?
    var expandedStems: Set<SoundStemRole> = []
    var openedClipLanes = false
    var slotPageByRole: [SoundStemRole: Int] = [:]
    var rangeStartFrame: Int?
    var rangeEndFrameExclusive: Int?
    var rangeFPS: Double = 30
    var inspectorTab: StudioInspectorTab = .mix
    var savedMotionView: (offset: Double, span: Double)?
    var showsAutomation = false
    var showAIActionsPopover = false
    var comparison = SoundComparisonState()
    let meter = SoundStudioMeter()
    @ObservationIgnored let slotCache = SoundStemSlotCache()
    @ObservationIgnored var comparisonController: SoundStudioComparison?

    var range: SoundTimelineRange? {
        guard let lo = rangeStartFrame, let hi = rangeEndFrameExclusive, hi > lo else { return nil }
        return SoundTimelineRange(startFrame: lo, endFrameExclusive: hi, fps: rangeFPS)
    }

    func resetTransient() {
        soloStem = nil
        focusedStem = nil
        slotPageByRole.removeAll()
        rangeStartFrame = nil
        rangeEndFrameExclusive = nil
        showAIActionsPopover = false
        savedMotionView = nil
        inspectorTab = .mix
        comparisonController?.stop()
        comparison.reset()
        meter.reset()
        slotCache.clear()
    }
}
