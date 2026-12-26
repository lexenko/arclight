import ArclightCore
import Foundation
import Observation

/// Ephemeral and document-local. No draft, proposal or audition lives in the
/// project, Chat history, clipboard, undo stack or user defaults.
@Observable final class MomentSession {
    struct Receipt {
        let proposal: MomentProposal
        let saved: Scene
        let sequence: Int
    }

    var isPresented = false
    var focusDirection = false
    var instruction = ""
    var trimmedInstruction: String { instruction.trimmingCharacters(in: .whitespacesAndNewlines) }
    var excluded = Set<String>()
    var picked: Set<MomentScope.Key>?
    var choosing: Set<MomentScope.Key>?

    func followTimeline() {
        picked = nil
        choosing = nil
        excluded.removeAll()
        error = nil
    }
    var pending: MomentRequest?
    var proposal: MomentProposal?
    var receipt: Receipt?
    var side: SoundComparisonSide = .b
    var error: String?
    @ObservationIgnored var savedComparison: SoundComparisonState?
    @ObservationIgnored var transport: (time: Double, loop: Bool, stem: SoundStemRole?, solo: String?)?
    @ObservationIgnored var job: Task<Void, Never>?
    @ObservationIgnored var token: UUID?

    var reviewing: Bool { isPresented && proposal != nil }
    var needsAttention: Bool { proposal != nil || pending != nil }
    var reviewWindow: ClosedRange<Double>? { reviewing ? proposal?.playbackWindow : nil }
    var pinnedPassage: SoundTimelineRange? {
        guard isPresented, case .passage(let range) = proposal?.scope.kind ?? pending?.scope.kind else { return nil }
        return range
    }
    /// Keep the target visible in collapsed stacks without changing the user's selection.
    var auditionClip: String? {
        guard reviewing, let scope = proposal?.scope, scope.hasAudio, scope.editable.count == 1 else { return nil }
        return scope.editable[0].id
    }

    func cancel() {
        token = nil
        job?.cancel()
        job = nil
        pending = nil
    }

    deinit { job?.cancel() }
}

extension EditorDocument {
    var canDirectMoment: Bool {
        target == .scene(scene.id) && !isThumbnail && !isEmptyWorkspace && !cinema && overview == nil
    }

    /// The editor model stays on the saved scene for export, autosave and undo.
    /// Only the viewport reads the proposed picture during an audition.
    var momentPicture: Scene {
        if moment.reviewing, moment.side == .b, let proposal = moment.proposal, proposal.changesPicture {
            return proposal.after
        }
        return scene
    }

    var momentReady: Bool {
        guard moment.reviewing, let proposal = moment.proposal else { return false }
        guard proposal.changesAudio else { return true }
        let comparison = soundStudio.comparison
        return comparison.active && !comparison.preparing && comparison.error == nil
            && comparison.match != nil && soundStudio.comparisonController?.isReady == true
    }

    func openMoment(clip: SoundClipKey? = nil, focus: Bool = false) {
        closePerformance()
        guard canDirectMoment else { return }
        viewerOnly = false
        if !moment.isPresented, let receipt = moment.receipt,
            receipt.proposal.scope != momentScope().excluding(moment.excluded)
        {
            moment.receipt = nil
        }
        if !moment.needsAttention, let clip {
            moment.followTimeline()
            selectSoundClip(clip)
            clearSoundRange()
            moment.excluded.removeAll()
            moment.receipt = nil
        }
        if focus && !moment.needsAttention && moment.receipt == nil {
            moment.focusDirection = !momentScope().editable.isEmpty
        }
        guard !moment.isPresented else { return }
        moment.isPresented = true
        if let proposal = moment.proposal {
            if matchesMoment(proposal.request) {
                startMomentReview(proposal)
            } else {
                invalidateMoment()
            }
        }
    }

    func hideMoment() {
        guard moment.isPresented else { return }
        moment.cancel()
        stopMomentReview()
        moment.focusDirection = false
        moment.choosing = nil
        if moment.proposal == nil && moment.receipt == nil { moment.followTimeline() }
        moment.isPresented = false
    }

    func resetMoment() {
        hideMoment()
        moment.followTimeline()
        moment.proposal = nil
        moment.receipt = nil
        moment.instruction = ""
        moment.excluded.removeAll()
        moment.error = nil
    }

    func discardMoment() {
        moment.cancel()
        stopMomentReview()
        moment.proposal = nil
        moment.receipt = nil
        moment.error = nil
    }

    func invalidateMoment() {
        guard moment.needsAttention else { return }
        discardMoment()
        moment.error = MomentError.conflict.localizedDescription
    }

    func useWholeClip(_ range: SoundTimelineRange, id: String) {
        guard scene.sounds?.filter({ $0.id == id }).count == 1 else { return }
        moment.followTimeline()
        selectSoundClip(.sound(id: id))
        setSoundRange(frames: range.startFrame, endExclusive: range.endFrameExclusive)
        moment.excluded = Set(momentScope().editable.map(\.id)).subtracting([id])
        moment.error = nil
    }

    private func matchesMoment(_ request: MomentRequest) -> Bool {
        target == .scene(request.before.id) && scene == request.before && syncedScene == request.before
            && baseRev == request.before.rev && project == request.project
            && request.audioInputs == momentAudioInputs()
    }

    private func momentRequest() throws -> MomentRequest {
        guard canDirectMoment, moment.isPresented, !moment.needsAttention, !inGesture, busy == nil,
            soundStudio.printing == nil,
            existingChats?.runningCount ?? 0 == 0
        else { throw MomentError.busy }
        guard saveFailure == nil, reloadFailure == nil, saveNow().succeeded else { throw MomentError.save }
        let scope = momentScope().excluding(moment.excluded)
        guard !scope.editable.isEmpty, moment.choosing == nil else { throw MomentError.unsupported }
        if let picked = moment.picked, Set(scope.editable.map(\.key)) != picked { throw MomentError.conflict }
        guard scope.editable.count <= MomentScope.targetLimit else { throw MomentError.tooMany }
        if case .passage(let range) = scope.kind, scene.duration > 180, range.durationSeconds > 30 {
            throw MomentError.longPassage
        }
        return MomentRequest(
            scope: scope, before: scene, project: project, time: viewTime, audioInputs: momentAudioInputs())
    }

    func previewMoment(_ action: String, value: Double) {
        do {
            let request = try momentRequest()
            let edits = request.scope.editable.enumerated().map { index, target in
                if action == "emphasize" {
                    return target.role == nil
                        ? MomentEdit(slot: index + 1, operation: "scale", value: 108)
                        : MomentEdit(slot: index + 1, operation: "gainDB", value: 2)
                }
                if action == "soften" {
                    return target.role == nil
                        ? MomentEdit(slot: index + 1, operation: "opacity", value: 85)
                        : MomentEdit(slot: index + 1, operation: "gainDB", value: -3)
                }
                return MomentEdit(slot: index + 1, operation: action, value: value)
            }
            startMomentReview(try request.preview(edits, source: "Local edit"))
        } catch { moment.error = error.localizedDescription }
    }

    func requestMoment(using override: MomentProvider? = nil) {
        let instruction = moment.trimmedInstruction
        guard !instruction.isEmpty, instruction.count <= MomentRequest.instructionLimit else { return }
        do {
            let request = try momentRequest()
            let provider = try override ?? MomentProvider.current()
            let token = UUID()
            let label = ChatSettings.backend.title
            moment.pending = request
            moment.error = nil
            moment.token = token
            moment.job = Task { @MainActor [weak self] in
                let result: Result<MomentProposal, MomentError>
                do {
                    let edits = try await provider.propose(request, instruction: instruction)
                    try Task.checkCancellation()
                    result = .success(try request.preview(edits, source: label))
                } catch { result = .failure(error as? MomentError ?? .failed) }
                guard let self, self.moment.token == token, !Task.isCancelled else { return }
                self.moment.pending = nil
                self.moment.job = nil
                self.moment.token = nil
                guard self.matchesMoment(request) else {
                    self.moment.error = MomentError.conflict.localizedDescription
                    return
                }
                switch result {
                case .success(let proposal): self.startMomentReview(proposal)
                case .failure(let error): self.moment.error = error.localizedDescription
                }
            }
        } catch { moment.error = error.localizedDescription }
    }

    private func startMomentReview(_ proposal: MomentProposal) {
        playing = false
        moment.transport = (time, loopEnabled, soundStudio.soloStem, soloSound)
        moment.proposal = proposal
        moment.error = nil
        moment.side = .b
        if proposal.changesAudio {
            clearAnySolo()
            soundStudio.comparisonController?.stop()
            moment.savedComparison = soundStudio.comparison
            let comparison = SoundComparisonState()
            comparison.baselineScene = proposal.request.before
            comparison.candidateScene = proposal.after
            comparison.originalLevels = true
            comparison.active = true
            comparison.window = proposal.playbackWindow
            soundStudio.comparison = comparison
            prepareSoundComparison()
        }
        if let cue = proposal.cue(fps: fps) {
            time = clampedTime(cue)
            followPlayhead()
        } else {
            cueComparisonIfOutside()
        }
        redrawViewer()
    }

    private func stopMomentReview() {
        guard moment.reviewing else { return }
        playing = false
        if let transport = moment.transport {
            moment.transport = nil
            loopEnabled = transport.loop
            if time != transport.time { time = clampedTime(transport.time); followPlayhead() }
            if moment.savedComparison != nil {
                soundStudio.soloStem = transport.stem
                if selectedSound == transport.solo { soloSound = transport.solo }
            }
        }
        if let saved = moment.savedComparison {
            soundStudio.comparisonController?.stop()
            moment.savedComparison = nil
            soundStudio.comparison = saved
            if saved.active { prepareSoundComparison() }
        }
        redrawViewer()
    }

    func auditionMoment(_ side: SoundComparisonSide) {
        guard moment.reviewing, let proposal = moment.proposal else { return }
        moment.side = side
        if proposal.changesAudio { setSoundCompareSide(side) }
        redrawViewer()
    }

    func playMoment(restart: Bool = false) {
        guard momentReady, let window = moment.reviewWindow else { return }
        if restart {
            playing = false
            time = moment.proposal.flatMap { $0.changesAudio ? $0.cue(fps: fps) : nil } ?? window.lowerBound
        }
        togglePlay()
    }
}
