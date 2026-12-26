import ArclightCore
import Foundation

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
        let whole = coversWholeScene(action, target)
        if !whole, let explicit = target.range { return explicit }
        let grid = SoundFrameGrid(duration: target.sceneDuration, fps: target.fps)
        if whole { return grid.whole }
        let anchor = min(max(0, target.momentFrame), grid.frameCount)
        switch action {
        case .matchPicture, .shapeMovement:
            let length = grid.length(seconds: 6)
            let start = max(0, min(anchor - length / 2, grid.frameCount - length))
            return grid.range(start, start + length)
        case .buildTension, .dropToSilence:
            let lead = grid.length(seconds: action == .buildTension ? 2 : 1)
            let end = max(1, anchor)
            return grid.range(end - lead, end)
        case .auditionAlternatives:
            let half = grid.length(seconds: 1.5)
            return grid.range(anchor - half, anchor + min(half, grid.frameCount - anchor))
        case .scoreArc, .rebalanceMix:
            let start = min(anchor, grid.frameCount - 1)
            return grid.range(start, start + min(grid.length(seconds: 2), grid.frameCount - start))
        }
    }

    private static func coversWholeScene(_ action: SoundTimelineAction, _ target: SoundTimelineTarget) -> Bool {
        target.wholeScene && (action == .matchPicture || action == .rebalanceMix)
    }

    struct Draft {
        let reference: String
        let instruction: String
        let range: SoundTimelineRange
    }

    static func compose(
        action: SoundTimelineAction, target: SoundTimelineTarget
    ) -> Draft {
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

        lines += scopeLines(action, target, span: span)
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

        return Draft(reference: lines.joined(separator: "\n"), instruction: instruction(action, target), range: span)
    }

    private static func scopeLines(
        _ action: SoundTimelineAction, _ target: SoundTimelineTarget, span: SoundTimelineRange
    ) -> [String] {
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
        if coversWholeScene(action, target) {
            scopeLine += " wholeScene=true"
        }
        if action == .shapeMovement { scopeLine += " keep=music,voice,ambience" }
        let overlapping = target.clips.filter {
            $0.end > $0.start && $0.end > span.startSeconds && $0.start < span.endSeconds
        }
        let scoped = overlapping.filter { scopeStems.contains($0.role) }
        let selected = scoped.first { $0.id == target.selectedClipId }
        if let selected { scopeLine += " selected=\(selected.id)" }
        var lines = [scopeLine]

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
        return lines
    }

    private static func instruction(_ action: SoundTimelineAction, _ target: SoundTimelineTarget) -> String {
        let destination = target.markerName.map { "marker '\($0)'" } ?? "the chosen frame"
        let protect = target.keepVoice ? " Keep Voice untouched." : ""
        let instruction: String
        switch action {
        case .matchPicture:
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
            instruction =
                "Build tension across the lead-in into \(destination) with clean arrival and no unintended overhang past the cut."
        case .dropToSilence:
            instruction =
                "Drop the scoped stems to silence before \(destination). Make the pause audible and avoid clipping tails into the cut.\(protect)"
        case .auditionAlternatives:
            instruction =
                "Propose 2 meaningfully different audio approaches for this range and stem context so I can compare them side by side via ask_choice."
        case .rebalanceMix:
            instruction =
                target.wholeScene
                ? "Re-balance the whole-scene stem faders and clip levels so each role sits cleanly without competing."
                : "Re-balance the active clips in this range for clarity, headroom, and smooth handoffs."
        }
        return instruction
    }
}
