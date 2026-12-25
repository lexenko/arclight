import ArclightCore
import SwiftUI

/// Timeline-native AI audio direction actions.
enum SoundTimelineAction: String, CaseIterable, Identifiable, Sendable {
    case matchPicture
    case scoreArc
    case buildTension
    case dropToSilence
    case auditionAlternatives
    case rebalanceMix

    var id: String { rawValue }

    var title: String {
        switch self {
        case .matchPicture: return "Match sound to picture"
        case .scoreArc: return "Score this arc"
        case .buildTension: return "Build tension into this cut"
        case .dropToSilence: return "Drop to silence before cut"
        case .auditionAlternatives: return "Audition 2 alternatives"
        case .rebalanceMix: return "Re-balance mix"
        }
    }

    var symbol: String {
        switch self {
        case .matchPicture: return "film"
        case .scoreArc: return "music.note"
        case .buildTension: return "chart.line.uptrend.xyaxis"
        case .dropToSilence: return "speaker.slash"
        case .auditionAlternatives: return "rectangle.split.2x1"
        case .rebalanceMix: return "slider.horizontal.3"
        }
    }

    var detail: String {
        switch self {
        case .matchPicture: return "Save A if needed and draft a new sound direction."
        case .scoreArc: return "Write or shape Score across this span with planned gaps."
        case .buildTension: return "Build a rising lead-in into the chosen cut or frame."
        case .dropToSilence: return "Fade beds before the cut and keep the pause audible."
        case .auditionAlternatives: return "Propose 2 contrasting takes in context on a choice card."
        case .rebalanceMix: return "Propose per-stem and clip level adjustments."
        }
    }
}

/// Captured snapshot of timeline context at the exact instant an AI action is invoked.
struct SoundTimelineTarget: Equatable, Sendable {
    var sceneId: String
    var sceneRev: Int
    var fps: Double
    var sceneDuration: Double
    var range: SoundTimelineRange?
    var momentFrame: Int
    var momentSeconds: Double
    var markerName: String?
    var markerTime: Double?
    var stem: SoundStemRole?
    var selectedClipId: String?
    var keepVoice: Bool
    var wholeScene: Bool
    var overlappingClips: [(id: String, role: SoundStemRole, status: String)]
    var omittedClipCount: Int
    var stemFaders: [SoundStemRole: String]
    var intensity: SoundIntensity
    var directionSummary: String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sceneId == rhs.sceneId && lhs.sceneRev == rhs.sceneRev && lhs.fps == rhs.fps
            && lhs.sceneDuration == rhs.sceneDuration && lhs.range == rhs.range
            && lhs.momentFrame == rhs.momentFrame && lhs.momentSeconds == rhs.momentSeconds
            && lhs.markerName == rhs.markerName && lhs.markerTime == rhs.markerTime
            && lhs.stem == rhs.stem && lhs.selectedClipId == rhs.selectedClipId
            && lhs.keepVoice == rhs.keepVoice && lhs.wholeScene == rhs.wholeScene
            && lhs.omittedClipCount == rhs.omittedClipCount
            && lhs.stemFaders == rhs.stemFaders && lhs.intensity == rhs.intensity
            && lhs.directionSummary == rhs.directionSummary
            && lhs.overlappingClips.count == rhs.overlappingClips.count
            && zip(lhs.overlappingClips, rhs.overlappingClips).allSatisfy {
                $0.id == $1.id && $0.role == $1.role && $0.status == $1.status
            }
    }
}

/// Pure structured prompt builder for timeline AI audio direction.
enum SoundTimelinePrompt {
    static let maxListedClips = 8

    static func exactSeconds(_ value: Double) -> String {
        if value == 0 { return "0" }
        return String(value)
    }

    static func formatHeader(_ target: SoundTimelineTarget) -> String {
        let fpsText = Format.number(target.fps)
        return "[Sound Studio · scene \(target.sceneId) · rev \(target.sceneRev) · fps \(fpsText)]"
    }

    /// Resolve effective half-open range `[startFrame, endFrameExclusive)` for an action when no explicit range is set.
    static func resolvedRange(for action: SoundTimelineAction, target: SoundTimelineTarget) -> SoundTimelineRange {
        if let explicit = target.range { return explicit }
        let safeFPS = target.fps > 0 && target.fps.isFinite ? target.fps : 30
        let maxFrame = max(1, Int((target.sceneDuration * safeFPS).rounded()))
        let anchor = min(max(0, target.momentFrame), maxFrame)
        switch action {
        case .matchPicture:
            let length = target.wholeScene ? maxFrame : min(maxFrame, max(1, Int((6 * safeFPS).rounded())))
            let start = max(0, min(anchor - length / 2, maxFrame - length))
            return SoundTimelineRange(startFrame: start, endFrameExclusive: start + length, fps: safeFPS)
        case .buildTension:
            let lead = max(1, Int((2.0 * safeFPS).rounded()))
            let endF = max(1, anchor)
            let startF = max(0, endF - lead)
            return SoundTimelineRange(startFrame: startF, endFrameExclusive: max(startF + 1, endF), fps: safeFPS)
        case .dropToSilence:
            let lead = max(1, Int((1.0 * safeFPS).rounded()))
            let endF = max(1, anchor)
            let startF = max(0, endF - lead)
            return SoundTimelineRange(startFrame: startF, endFrameExclusive: max(startF + 1, endF), fps: safeFPS)
        case .auditionAlternatives:
            let half = max(1, Int((1.5 * safeFPS).rounded()))
            let startF = max(0, anchor - half)
            let endF = min(maxFrame, max(startF + 1, anchor + half))
            return SoundTimelineRange(startFrame: startF, endFrameExclusive: endF, fps: safeFPS)
        case .scoreArc, .rebalanceMix:
            if target.wholeScene {
                return SoundTimelineRange(startFrame: 0, endFrameExclusive: maxFrame, fps: safeFPS)
            }
            let span = max(1, Int((2.0 * safeFPS).rounded()))
            let startF = min(anchor, max(0, maxFrame - 1))
            let endF = min(maxFrame, max(startF + 1, startF + span))
            return SoundTimelineRange(startFrame: startF, endFrameExclusive: endF, fps: safeFPS)
        }
    }

    static func compose(
        action: SoundTimelineAction, target: SoundTimelineTarget
    ) -> (reference: String, instruction: String) {
        let span = resolvedRange(for: action, target: target)
        var lines: [String] = [formatHeader(target)]
        lines.append(
            "range startFrame=\(span.startFrame) startSeconds=\(exactSeconds(span.startSeconds)) endFrameExclusive=\(span.endFrameExclusive) endSeconds=\(exactSeconds(span.endSeconds))"
        )
        if let marker = target.markerName {
            let mt = target.markerTime ?? target.momentSeconds
            lines.append("cut marker=\(marker) frame=\(target.momentFrame) time=\(exactSeconds(mt))")
        } else if action == .buildTension || action == .dropToSilence {
            lines.append("cut frame=\(target.momentFrame) time=\(exactSeconds(target.momentSeconds))")
        } else {
            lines.append("moment frame=\(target.momentFrame) time=\(exactSeconds(target.momentSeconds))")
        }

        let scopeStems: [SoundStemRole]
        switch action {
        case .scoreArc:
            scopeStems = [.music]
        case .matchPicture, .dropToSilence:
            scopeStems = target.keepVoice ? [.music, .ambience, .sfx] : SoundStemRole.ordered
        case .buildTension, .auditionAlternatives, .rebalanceMix:
            if let s = target.stem {
                scopeStems = [s]
            } else {
                scopeStems = SoundStemRole.ordered
            }
        }
        var scopeLine = "scope stems=\(scopeStems.map(\.rawValue).joined(separator: ","))"
        if action == .dropToSilence || action == .matchPicture, target.keepVoice {
            scopeLine += " keep=voice"
        }
        if action == .rebalanceMix || action == .matchPicture, target.wholeScene, target.range == nil {
            scopeLine += " wholeScene=true"
        }
        if let sel = target.selectedClipId {
            scopeLine += " selected=\(sel)"
        }
        lines.append(scopeLine)

        if !target.overlappingClips.isEmpty {
            let listed = target.overlappingClips.prefix(maxListedClips).map { clip -> String in
                let suffix = clip.status.isEmpty ? "" : ":\(clip.status)"
                return "\(clip.id) (\(clip.role.rawValue)\(suffix))"
            }.joined(separator: ", ")
            let omitted = target.omittedClipCount > 0 ? " (+\(target.omittedClipCount) more)" : ""
            lines.append("active clips: \(listed)\(omitted)")
        }

        let nonUnity = SoundStemRole.ordered.compactMap { role -> String? in
            guard let label = target.stemFaders[role] else { return nil }
            return "\(role.rawValue)=\(label)"
        }
        if !nonUnity.isEmpty {
            lines.append("stems: \(nonUnity.joined(separator: ", "))")
        }
        lines.append("scene intensity=\(target.intensity.rawValue)")
        if let dir = target.directionSummary, !dir.isEmpty {
            lines.append("direction: \(dir)")
        }

        let instruction: String
        switch action {
        case .matchPicture:
            let protect = target.keepVoice ? " Keep Voice untouched." : ""
            instruction = """
                The sound feels wrong for the picture. Keep the picture, timing and audio outside this range intact.\(protect)
                Inspect this shot and, if available and permitted, hear the full mix with audio_listen picture:true. What does the sound imply that the image contradicts? Consider perspective, emotional tone and what has yet to happen. Recast the mismatched cues in this range and check the new mix with the same frames. Keep each part editable.
                """
        case .scoreArc:
            instruction =
                "Score this arc across the range in the Score stem. Describe the musical shape and any intentional gaps."
        case .buildTension:
            let dest = target.markerName.map { "marker '\($0)'" } ?? "the chosen frame"
            instruction =
                "Build tension across the lead-in into \(dest) with clean arrival and no unintended overhang past the cut."
        case .dropToSilence:
            let dest = target.markerName.map { "marker '\($0)'" } ?? "the chosen frame"
            let voiceClause = target.keepVoice ? " Keep Voice untouched." : ""
            instruction =
                "Drop the scoped stems to silence before \(dest). Make the pause audible and avoid clipping tails into the cut.\(voiceClause)"
        case .auditionAlternatives:
            instruction =
                "Propose 2 meaningfully different audio approaches for this range and stem context so I can compare them side by side via ask_choice."
        case .rebalanceMix:
            instruction =
                target.wholeScene
                ? "Re-balance the whole-scene stem faders and clip levels so each role sits cleanly without competing."
                : "Re-balance the active clips in this range for clarity, headroom, and smooth handoffs."
        }

        return (lines.joined(separator: "\n"), instruction)
    }
}

extension EditorDocument {
    func makeSoundTimelineTarget(
        at time: Double? = nil,
        stem: SoundStemRole? = nil,
        clip: SoundClipKey? = nil,
        marker: Marker? = nil,
        keepVoice: Bool = true,
        wholeScene: Bool = false
    ) -> SoundTimelineTarget {
        let safeFPS = fps > 0 && fps.isFinite ? fps : 30
        let chosenTime = marker?.t ?? time ?? viewTime
        let clampedTime = max(0, min(scene.duration, chosenTime))
        let momentFrame = Int((clampedTime * safeFPS).rounded())

        let explicitRange: SoundTimelineRange? = {
            guard let r = soundStudio.range else { return nil }
            if let time, time < r.startSeconds - 1e-6 || time > r.endSeconds + 1e-6 {
                return nil
            }
            return r
        }()

        let nearMarker: Marker? =
            marker
            ?? (scene.markers ?? []).min { abs($0.t - clampedTime) < abs($1.t - clampedTime) }.flatMap {
                abs($0.t - clampedTime) <= 0.5 / safeFPS + 0.02 ? $0 : nil
            }

        let checkRange: ClosedRange<Double> = explicitRange?.closedRange ?? (clampedTime...clampedTime)
        let layout = soundStemLayout(includeReference: true)
        var overlapping: [(id: String, role: SoundStemRole, status: String)] = []
        for row in layout.rows {
            for p in row.placements {
                let intersects =
                    p.clip.audibleEnd >= checkRange.lowerBound - 1e-6
                    && p.clip.audibleStart <= checkRange.upperBound + 1e-6
                guard intersects else { continue }
                let id = p.isReference ? "@audio" : (p.ref.id ?? p.ref.src)
                var flags: [String] = []
                if p.isMissingMedia { flags.append("missing") }
                if p.isMutedByClip || p.isMutedByStem { flags.append("muted") }
                if p.isIntensityExcluded { flags.append("excluded") }
                overlapping.append((id: id, role: p.role, status: flags.joined(separator: "/")))
            }
        }
        let omitted = max(0, overlapping.count - SoundTimelinePrompt.maxListedClips)
        let listed = Array(overlapping.prefix(SoundTimelinePrompt.maxListedClips))

        var faders: [SoundStemRole: String] = [:]
        for role in SoundStemRole.ordered {
            let m = stemMix(role)
            if !m.isNeutral {
                faders[role] = m.isMuted ? "muted" : AudioClip.dB(m.effectiveGain)
            }
        }

        let dirSummary = project.audioDirection.flatMap { d -> String? in
            var parts: [String] = []
            if let m = d.music { parts.append("music=\(m.rawValue)") }
            if let c = d.character { parts.append("character=\(c.rawValue)") }
            if let sp = d.space { parts.append("space=\(sp.rawValue)") }
            if let p = d.perspective { parts.append("perspective=\(p.rawValue) (\(p.guidance))") }
            if let i = d.intensity { parts.append("aiIntensity=\(i.rawValue)") }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }

        let selectedClipId: String? = {
            if let clip { return clip.selectionId }
            return selectedSound
        }()

        return SoundTimelineTarget(
            sceneId: scene.id,
            sceneRev: scene.rev,
            fps: safeFPS,
            sceneDuration: scene.duration,
            range: explicitRange,
            momentFrame: momentFrame,
            momentSeconds: Double(momentFrame) / safeFPS,
            markerName: nearMarker?.name,
            markerTime: nearMarker?.t,
            stem: stem ?? soundStudio.focusedStem,
            selectedClipId: selectedClipId,
            keepVoice: keepVoice,
            wholeScene: wholeScene,
            overlappingClips: listed,
            omittedClipCount: omitted,
            stemFaders: faders,
            intensity: scene.soundIntensity ?? .full,
            directionSummary: dirSummary
        )
    }

    func draftSoundTimelineAction(_ action: SoundTimelineAction, target: SoundTimelineTarget? = nil) {
        let resolvedTarget = target ?? makeSoundTimelineTarget()
        let composed = SoundTimelinePrompt.compose(action: action, target: resolvedTarget)
        if Pref.chatEnabled {
            if action == .matchPicture, soundStudio.active, !soundStudio.comparison.hasBaseline,
                resolvedTarget.sceneId == scene.id, resolvedTarget.sceneRev == scene.rev, !scene.audibleClips.isEmpty
            {
                captureSoundBaseline(label: "Before sound direction")
            }
            chat.annotations.append(
                ChatController.Annotation(reference: composed.reference, note: composed.instruction))
            NotificationCenter.default.post(name: .showSoundStudioChat, object: self)
            flash("Added “\(action.title)” to AI Chat draft")
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(composed.reference + "\n" + composed.instruction, forType: .string)
            flash("Chat is disabled · copied “\(action.title)” brief to clipboard")
        }
    }
}

struct SoundAIActionMenu: View {
    let doc: EditorDocument
    let target: SoundTimelineTarget
    let dismiss: () -> Void

    @State private var keepVoice = true
    @State private var wholeScene = false

    var body: some View {
        let range = target.range
        VStack(alignment: .leading, spacing: 2) {
            PopoverMenuSection(
                range.map {
                    "Direct with AI · \(TransportBar.timecode($0.startSeconds))–\(TransportBar.timecode($0.endSeconds))"
                } ?? "Direct with AI · \(TransportBar.timecode(target.momentSeconds)) (f\(target.momentFrame))"
            )
            ForEach(SoundTimelineAction.allCases) { action in
                PopoverMenuRow(title: action.title, detail: action.detail, symbol: action.symbol) {
                    var adjusted = target
                    adjusted.keepVoice = keepVoice
                    adjusted.wholeScene = wholeScene
                    dismiss()
                    doc.draftSoundTimelineAction(action, target: adjusted)
                }
            }
            PopoverMenuDivider()
            PopoverMenuRow(
                title: "Keep Voice untouched",
                symbol: keepVoice ? "checkmark.circle.fill" : "circle",
                checked: keepVoice
            ) {
                keepVoice.toggle()
            }
            PopoverMenuRow(
                title: "Whole scene (Match / Re-balance)",
                symbol: wholeScene ? "checkmark.circle.fill" : "circle",
                checked: wholeScene
            ) {
                wholeScene.toggle()
            }
        }
    }
}
