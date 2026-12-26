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

extension EditorDocument {
    func makeSoundTimelineTarget(
        at time: Double? = nil,
        stem: SoundStemRole? = nil,
        clip: SoundClipKey? = nil,
        marker: Marker? = nil,
        keepVoice: Bool = true,
        wholeScene: Bool = false
    ) -> SoundTimelineTarget {
        let grid = soundFrameGrid
        let chosenTime = marker?.t ?? time ?? viewTime
        let clampedTime = max(0, min(scene.duration, chosenTime))
        let momentFrame = grid.frame(at: clampedTime)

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
                abs($0.t - clampedTime) <= 0.5 / grid.fps + 0.02 ? $0 : nil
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
            fps: grid.fps,
            sceneDuration: scene.duration,
            range: explicitRange,
            momentFrame: momentFrame,
            momentSeconds: Double(momentFrame) / grid.fps,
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
            let current =
                soundStudio.active && resolvedTarget.sceneId == scene.id && resolvedTarget.sceneRev == scene.rev
            if current, action == .shapeMovement {
                setSoundRange(frames: composed.range.startFrame, endExclusive: composed.range.endFrameExclusive)
            }
            if current, action == .matchPicture || action == .shapeMovement,
                !soundStudio.comparison.hasBaseline, !scene.audibleClips.isEmpty
            {
                captureSoundBaseline(label: "Before sound direction")
            }
            let summary = SoundRequestSummary(action: action, range: composed.range)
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
