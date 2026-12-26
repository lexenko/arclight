import ArclightCore
import SwiftUI

/// Clip previews are independent of the timeline transport, its loop and the A/B players.
/// Hold the temporary mix until playback finishes, and invalidate late renders on selection changes.
@Observable final class StudioClipAudition {
    enum State { case idle, preparing, playing }
    private struct SilentPreview: LocalizedError {
        var errorDescription: String? { "No signal here. Check the levels or try another part of the clip." }
    }
    private(set) var state = State.idle
    private static let queue = DispatchQueue(label: "arclight.studio.audition", qos: .userInitiated)
    private let player: any StudioLibraryPlayback
    @ObservationIgnored private var work: DispatchWorkItem?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var mix: ProjectMix?

    init(player: any StudioLibraryPlayback = StudioLibraryPlayer()) {
        self.player = player
    }

    deinit {
        work?.cancel()
        player.stop()
    }

    static func window(for clip: AudioClip, at time: Double) -> ClosedRange<Double>? {
        let lo = clip.audibleStart
        let hi = clip.audibleEnd
        guard hi > lo else { return nil }
        let start = time >= lo && time < hi ? time : lo
        return start...min(hi, start + 6)
    }

    func toggle(in doc: EditorDocument, id: String) {
        guard state == .idle else { stop(); return }
        guard !doc.playing, !doc.moment.reviewing, doc.selectedSound == id,
            let key = doc.soundClipKey(forSelection: id),
            let ref = doc.soundRef(key), let clip = doc.soundClip(ref)?.0
        else { return }
        guard doc.monitorVolume > 0 else { doc.flash("Monitor muted"); return }
        guard let range = Self.window(for: clip, at: doc.time) else { doc.flash("Clip outside the scene"); return }
        // A library preview stops when its tab closes. Never start two previews together.
        if doc.soundStudio.browserTab == .library { doc.soundStudio.browserTab = .clips }
        let assets = doc.assets
        let input = AudioPlayback.Input(doc.scene, solo: id, assets: assets)
        let token = generation
        state = .preparing
        let job = DispatchWorkItem { [weak self, weak doc] in
            let result = Result<ProjectMix, Error> {
                let rendered = SoundCompareMix.renderWindow(input.scene, assets: assets, range: range)
                guard rendered.missing.isEmpty else { throw AssetAudioPreviewError.missingFile }
                guard rendered.audio.count > 0 else { throw AssetAudioPreviewError.emptyFile }
                guard rendered.audio.peak > 0 else { throw SilentPreview() }
                return try ProjectMix(rendered.audio, includePeaks: false)
            }
            DispatchQueue.main.async { [weak self, weak doc] in
                guard let self, token == self.generation else { return }
                self.work = nil
                guard let doc, !doc.playing, !doc.moment.reviewing, doc.selectedSound == id, doc.soundRef(key) == ref
                else {
                    self.stop()
                    return
                }
                do {
                    let file = try result.get()
                    self.mix = file
                    self.state = .playing
                    self.player.level = doc.monitorVolume
                    try self.player.start(file.url) { [weak self, weak doc] result in
                        guard let self, token == self.generation else { return }
                        self.stop()
                        if case .failure(let error) = result { doc?.flash(error.localizedDescription) }
                    }
                } catch {
                    self.stop()
                    doc.flash(error.localizedDescription)
                }
            }
        }
        work = job
        Self.queue.async(execute: job)
    }

    func stop() {
        generation &+= 1
        work?.cancel()
        work = nil
        player.stop()
        mix = nil
        state = .idle
    }
}

struct StudioAuditionButton: View {
    let doc: EditorDocument
    let id: String
    let ref: AudioRef
    @State private var preview = StudioClipAudition()

    var body: some View {
        let active = preview.state != .idle
        Button {
            guard !doc.studioShortcutInTextField else { return }
            preview.toggle(in: doc, id: id)
        } label: {
            HStack(spacing: 5) {
                if preview.state == .preparing {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: active ? "stop.fill" : "play.fill").font(.system(size: 10))
                }
                Text(active ? "Stop" : "Audition")
            }.frame(minWidth: 68)
        }
        .keyboardShortcut(.return, modifiers: .option)
        .buttonStyle(PillButtonStyle(primary: active, compact: true))
        .disabled(doc.playing || doc.moment.reviewing)
        .accessibilityLabel(active ? "Stop audition" : "Audition clip")
        .help(
            doc.moment.reviewing
                ? "Use Before and Proposed in Direct a Moment to audition this change"
                : doc.playing
                    ? "Pause playback to audition this clip"
                    : "Hear up to six seconds from the playhead or clip start without moving the playhead (⌥↩)"
        )
        .onChange(of: ref) { preview.stop() }
        .onChange(of: doc.playing) { preview.stop() }
        .onChange(of: doc.moment.reviewing) { preview.stop() }
        .onChange(of: doc.time) { if preview.state != .idle { preview.stop() } }
        .onChange(of: doc.monitorVolume) { preview.stop() }
        .onChange(of: doc.scene.stemMix) { preview.stop() }
        .onChange(of: doc.scene.room) { preview.stop() }
        .onChange(of: doc.soloSound) { preview.stop() }
        .onChange(of: doc.soundStudio.soloStem) { preview.stop() }
        .onChange(of: doc.soundStudio.active) { preview.stop() }
        .onChange(of: doc.soundStudio.inspectorTab) { preview.stop() }
        .onChange(of: doc.soundStudio.browserTab) { if doc.soundStudio.browserTab == .library { preview.stop() } }
        .onChange(of: doc.soundStudio.comparison.side) { preview.stop() }
        .onChange(of: doc.soundStudio.comparison.active) { preview.stop() }
        .onDisappear { preview.stop() }
    }
}

/// A compact view of the actual trimmed source. Keep the sampler bounded on long loops.
struct StudioClipWaveform: View {
    let clip: AudioClip
    let peaks: [Float]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let bars = max(1, Int((size.width / 2.5).rounded()))
            let step = (clip.audibleEnd - clip.audibleStart) / Double(bars)
            guard !peaks.isEmpty, step > 0 else { return }
            var path = Path()
            for index in 0..<bars {
                let time = clip.audibleStart + Double(index) * step
                let end = time + (clip.isLooped ? min(step, 0.1) : step)
                let peak = min(1, CGFloat(clip.waveformPeak(peaks, from: time, to: end)))
                let h = max(0.5, peak.squareRoot() * (size.height / 2 - 1))
                let x = (CGFloat(index) + 0.5) * size.width / CGFloat(bars)
                path.move(to: CGPoint(x: x, y: size.height / 2 - h))
                path.addLine(to: CGPoint(x: x, y: size.height / 2 + h))
            }
            context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }.accessibilityHidden(true)
    }
}
