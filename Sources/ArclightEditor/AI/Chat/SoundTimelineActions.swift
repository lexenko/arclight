import ArclightCore
import SwiftUI

/// Timeline-native AI audio direction actions.
enum SoundTimelineAction: String, CaseIterable, Identifiable, Sendable {
    case matchPicture
    case shapeMovement
    case scoreArc
    case buildTension
    case dropToSilence
    case auditionAlternatives
    case rebalanceMix

    var id: String { rawValue }

    var title: String {
        switch self {
        case .matchPicture: return "Match sound to picture"
        case .shapeMovement: return "Shape movement sound"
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
        case .shapeMovement: return "waveform.path"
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
        case .shapeMovement: return "Follow motion with Foley. Keep music, voice and ambience intact."
        case .scoreArc: return "Write or shape Score across this span with planned gaps."
        case .buildTension: return "Build a rising lead-in into the chosen cut or frame."
        case .dropToSilence: return "Fade beds before the cut and keep the pause audible."
        case .auditionAlternatives: return "Propose 2 contrasting takes in context on a choice card."
        case .rebalanceMix: return "Propose per-stem and clip level adjustments."
        }
    }
}

/// Only for displaying a draft. The full, precise reference travels with the note.
struct SoundRequestSummary: Equatable {
    let action: SoundTimelineAction
    let range: SoundTimelineRange

    var interval: String {
        TransportBar.timecode(range.startSeconds) + " – " + TransportBar.timecode(range.endSeconds)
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
    struct Clip: Equatable, Sendable {
        let id: String
        let role: SoundStemRole
        let status: String
        let start: Double
        let end: Double
    }
    var clips: [Clip]
    var stemFaders: [SoundStemRole: String]
    var intensity: SoundIntensity
    var directionSummary: String?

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

    /// User messages keep their original text for copying, editing and replay.
    /// Only fold the structured reference at the start of a Sound draft.
    static func messageWithoutContext(_ text: String) -> String? {
        guard text.hasPrefix("[Sound Studio · scene "),
            let range = text.range(of: "]\nrange startFrame="),
            let intensity = text.range(of: "\nscene intensity=", range: range.upperBound..<text.endIndex),
            let divider = text.range(of: " — ", range: intensity.upperBound..<text.endIndex),
            !text[..<divider.lowerBound].contains("\n\n"), divider.upperBound < text.endIndex
        else { return nil }
        return String(text[divider.upperBound...])
    }

    /// Resolve effective half-open range `[startFrame, endFrameExclusive)` for an action when no explicit range is set.
    static func resolvedRange(for action: SoundTimelineAction, target: SoundTimelineTarget) -> SoundTimelineRange {
        let whole = target.wholeScene && (action == .matchPicture || action == .rebalanceMix)
        if !whole, let explicit = target.range { return explicit }
        let safeFPS = target.fps > 0 && target.fps.isFinite ? target.fps : 30
        let maxFrame = max(1, Int((target.sceneDuration * safeFPS).rounded()))
        let anchor = min(max(0, target.momentFrame), maxFrame)
        switch action {
        case .matchPicture, .shapeMovement:
            let length = whole ? maxFrame : min(maxFrame, max(1, Int((6 * safeFPS).rounded())))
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
            if whole {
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
        case .shapeMovement:
            scopeStems = [.sfx]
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
        if action == .rebalanceMix || action == .matchPicture, target.wholeScene {
            scopeLine += " wholeScene=true"
        }
        if action == .shapeMovement { scopeLine += " keep=music,voice,ambience" }
        let overlapping = target.clips.filter {
            $0.end > $0.start && $0.end > span.startSeconds && $0.start < span.endSeconds
        }
        let scoped = overlapping.filter { scopeStems.contains($0.role) }
        let selected = scoped.first { $0.id == target.selectedClipId }
        if let selected { scopeLine += " selected=\(selected.id)" }
        lines.append(scopeLine)

        if !overlapping.isEmpty {
            var ordered = scoped
            if let selected, let index = ordered.firstIndex(of: selected) {
                ordered.remove(at: index)
                ordered.insert(selected, at: 0)
            }
            ordered += overlapping.filter { !scopeStems.contains($0.role) }
            let listed = ordered.prefix(maxListedClips).map { clip -> String in
                let suffix = clip.status.isEmpty ? "" : ":\(clip.status)"
                return "\(clip.id) (\(clip.role.rawValue)\(suffix))"
            }.joined(separator: ", ")
            let omittedClipCount = max(0, ordered.count - maxListedClips)
            let omitted = omittedClipCount > 0 ? " (+\(omittedClipCount) more)" : ""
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
        case .shapeMovement:
            instruction = """
                Shape only Foley inside this range. Keep picture, timing, score, voice, ambience and audio outside the range unchanged. Keep the edit local even for clips crossing a boundary.
                Follow the subject through travel, reversals and arrivals. Check where its sound jumps forward, changes material or disappears under music. Keep intentional quiet. Try changing texture, distance or stereo position before adding hits. Compare the same frames and full mix before and after with audio_listen picture:true when permitted and available. Otherwise use mix_check and identify what remains unheard.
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
            // In Studio the click identifies the moment or clip, while the marks define the edit span.
            if !soundStudio.active, let time, time < r.startSeconds - 1e-6 || time > r.endSeconds + 1e-6 {
                return nil
            }
            return r
        }()

        let nearMarker: Marker? =
            marker
            ?? (scene.markers ?? []).min { abs($0.t - clampedTime) < abs($1.t - clampedTime) }.flatMap {
                abs($0.t - clampedTime) <= 0.5 / safeFPS + 0.02 ? $0 : nil
            }

        // The user picks an action and scope after opening the menu.
        let layout = soundStemLayout(includeReference: true)
        var clips: [SoundTimelineTarget.Clip] = []
        for row in layout.rows {
            for p in row.placements {
                let id = p.isReference ? "@audio" : (p.ref.id ?? p.ref.src)
                var flags: [String] = []
                if p.isMissingMedia { flags.append("missing") }
                if p.isMutedByClip || p.isMutedByStem { flags.append("muted") }
                if p.isIntensityExcluded { flags.append("excluded") }
                clips.append(
                    .init(
                        id: id, role: p.role, status: flags.joined(separator: "/"), start: p.clip.audibleStart,
                        end: p.clip.audibleEnd))
            }
        }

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
            clips: clips,
            stemFaders: faders,
            intensity: scene.soundIntensity ?? .full,
            directionSummary: dirSummary
        )
    }

    func draftSoundTimelineAction(_ action: SoundTimelineAction, target: SoundTimelineTarget? = nil) {
        var resolvedTarget = target ?? makeSoundTimelineTarget()
        if action == .shapeMovement, resolvedTarget.range == nil, resolvedTarget.sceneId == scene.id {
            resolvedTarget.range = soundStudio.range
        }
        let composed = SoundTimelinePrompt.compose(action: action, target: resolvedTarget)
        if Pref.chatEnabled {
            if action == .shapeMovement, soundStudio.active, resolvedTarget.sceneId == scene.id,
                resolvedTarget.sceneRev == scene.rev
            {
                let span = SoundTimelinePrompt.resolvedRange(for: action, target: resolvedTarget)
                setSoundRange(frames: span.startFrame, endExclusive: span.endFrameExclusive)
            }
            if action == .matchPicture || action == .shapeMovement, soundStudio.active,
                !soundStudio.comparison.hasBaseline,
                resolvedTarget.sceneId == scene.id, resolvedTarget.sceneRev == scene.rev, !scene.audibleClips.isEmpty
            {
                captureSoundBaseline(label: "Before sound direction")
            }
            let summary = SoundRequestSummary(
                action: action, range: SoundTimelinePrompt.resolvedRange(for: action, target: resolvedTarget))
            chat.annotations.append(
                ChatController.Annotation(
                    reference: composed.reference, note: composed.instruction, soundRequest: summary))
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
            let scope =
                range.map {
                    TransportBar.timecode($0.startSeconds) + " – " + TransportBar.timecode($0.endSeconds)
                } ?? TransportBar.timecode(target.momentSeconds)
            PopoverMenuSection((Pref.chatEnabled ? "Draft in Chat" : "Copy request") + " · " + scope)
            ForEach(SoundTimelineAction.allCases) { action in
                PopoverMenuRow(title: action.title, symbol: action.symbol) {
                    var adjusted = target
                    adjusted.keepVoice = keepVoice
                    adjusted.wholeScene = wholeScene
                    dismiss()
                    doc.draftSoundTimelineAction(action, target: adjusted)
                }
                .help(action.detail).accessibilityHint(action.detail)
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Ask to preserve voice", checked: keepVoice) {
                keepVoice.toggle()
            }
            PopoverMenuRow(title: "Whole scene", detail: "For Match and Re-balance", checked: wholeScene) {
                wholeScene.toggle()
            }
        }
    }
}
