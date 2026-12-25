import ArclightCore
import SwiftUI

struct ChoiceVisual: View {
    let doc: EditorDocument
    @ObservedObject var frames: ChoiceFrames
    let visual: ChatChoice.Visual
    let playing: Bool
    var width: Double = 320
    var times: [Double]?
    var inspectText = false
    var moodStripCycle = false
    @State private var playbackStart: Date?

    struct MoodCrossfade: Equatable {
        let current: Int
        let next: Int
        let blend: Double
    }

    static let moodStepDuration: Double = 0.85
    static let moodCrossfadeDuration: Double = 0.30

    static func moodCrossfade(elapsed: Double, count: Int) -> MoodCrossfade {
        guard count > 1, elapsed.isFinite, elapsed > 0 else {
            return MoodCrossfade(current: 0, next: 0, blend: 0)
        }
        let total = elapsed / moodStepDuration
        let step = Int(floor(total))
        let current = step % count
        let next = (current + 1) % count
        let frac = total - floor(total)
        let fadeFrac = min(0.95, max(0.05, moodCrossfadeDuration / moodStepDuration))
        let holdFrac = 1.0 - fadeFrac
        guard frac > holdFrac else {
            return MoodCrossfade(current: current, next: next, blend: 0)
        }
        let u = min(1, max(0, (frac - holdFrac) / fadeFrac))
        let smooth = u * u * (3 - 2 * u)
        return MoodCrossfade(current: current, next: next, blend: smooth)
    }

    var body: some View {
        Group {
            if let scene = frames.scene(doc, visual.scene) {
                let aspect = Self.aspect(doc, scene: scene)
                if moodStripCycle {
                    moodStrip(scene, aspect, stripTimes: times ?? visual.times)
                } else if visual.loop {
                    loop(scene, aspect)
                } else if inspectText, visual.times.count == 1, let time = visual.times.first,
                    scene.nodes.contains(where: { $0.type == "text" })
                {
                    let resolution = max(width, min(1280, 1280 * aspect))
                    let image = frames.image(doc, scene, time, resolution)
                    VStack(spacing: 5) {
                        frame(
                            image, aspect, failed: frames.isFailed(scene, time, resolution),
                            retry: { frames.retryFrame(scene, time, resolution) })
                        if let image {
                            LookTypeDetail(scene: scene, project: doc.project, time: time, image: image)
                        }
                    }
                } else {
                    HStack(spacing: 3) {
                        ForEach(Array((times ?? visual.times).enumerated()), id: \.offset) { _, t in
                            frame(
                                frames.image(doc, scene, t, width), aspect,
                                failed: frames.isFailed(scene, t, width),
                                retry: { frames.retryFrame(scene, t, width) })
                        }
                    }
                }
            } else {
                placeholder("Draft no longer exists", Self.aspect(doc))
            }
        }
    }

    private func moodStrip(_ scene: Scene, _ aspect: Double, stripTimes: [Double]) -> some View {
        let effectiveTimes = stripTimes.isEmpty ? [0.0] : stripTimes
        return Group {
            if playing && effectiveTimes.count > 1 {
                SwiftUI.TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !playing)) { ctx in
                    let imgs = effectiveTimes.map { frames.image(doc, scene, $0, width) }
                    let elapsed = max(0, playbackStart.map { ctx.date.timeIntervalSince($0) } ?? 0)
                    let state = Self.moodCrossfade(elapsed: elapsed, count: effectiveTimes.count)
                    let curTime = effectiveTimes[state.current]
                    ZStack {
                        frame(
                            imgs[state.current], aspect,
                            failed: frames.isFailed(scene, curTime, width),
                            retry: { frames.retryFrame(scene, curTime, width) })
                        if state.blend > 0.001, let nextImg = imgs[state.next] {
                            frame(nextImg, aspect)
                                .opacity(state.blend)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        HStack(spacing: 4) {
                            ForEach(effectiveTimes.indices, id: \.self) { idx in
                                let active = state.blend > 0.5 ? idx == state.next : idx == state.current
                                Circle()
                                    .fill(active ? Color.white : Color.white.opacity(0.4))
                                    .frame(width: 4.5, height: 4.5)
                            }
                        }
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(.black.opacity(0.45)))
                        .padding(.bottom, 5)
                        .allowsHitTesting(false)
                    }
                }
            } else {
                HStack(spacing: 3) {
                    ForEach(Array(effectiveTimes.enumerated()), id: \.offset) { _, t in
                        frame(
                            frames.image(doc, scene, t, width), aspect,
                            failed: frames.isFailed(scene, t, width),
                            retry: { frames.retryFrame(scene, t, width) })
                    }
                }
            }
        }
        .onChange(of: playing, initial: true) { _, isOn in
            playbackStart = isOn ? Date() : nil
        }
    }

    private func loop(_ scene: Scene, _ aspect: Double) -> some View {
        let times = ChoiceFrames.loopTimes(scene)
        return SwiftUI.TimelineView(.animation(minimumInterval: 1 / ChoiceFrames.loopFPS, paused: !playing)) { ctx in
            if playing {
                let imgs = times.map { frames.image(doc, scene, $0, width) }
                let ready = imgs.compactMap { $0 }.count
                let elapsed = playbackStart.map { ctx.date.timeIntervalSince($0) } ?? 0
                let i = ChatChoice.Visual.loopIndex(elapsed: elapsed, duration: scene.duration, count: times.count)
                let failed = ready == times.count ? nil : times.first { frames.isFailed(scene, $0, width) }
                frame(
                    failed == nil ? imgs[i] : nil, aspect, failed: failed != nil,
                    retry: { if let failed { frames.retryFrame(scene, failed, width) } }
                )
                .onChange(of: ready == times.count, initial: true) { _, complete in
                    playbackStart = complete ? ctx.date : nil
                }
                .overlay(alignment: .bottomLeading) {
                    if ready < times.count {
                        GeometryReader { g in
                            Rectangle()
                                .fill(UI.ai.opacity(0.75))
                                .frame(
                                    width: g.size.width * CGFloat(ready) / CGFloat(max(1, times.count)),
                                    height: 2)
                        }
                        .frame(height: 2)
                        .allowsHitTesting(false)
                    }
                }
            } else {
                let i = times.count / 2
                frame(
                    frames.image(doc, scene, times[i], width), aspect,
                    failed: frames.isFailed(scene, times[i], width),
                    retry: { frames.retryFrame(scene, times[i], width) })
            }
        }
    }

    private func frame(
        _ img: CGImage?, _ aspect: Double, failed: Bool = false, retry: (() -> Void)? = nil
    )
        -> some View
    {
        ZStack {
            Checker().opacity(0.5)
            if let img {
                Image(decorative: img, scale: 1).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
            } else if failed {
                VStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 11)).foregroundStyle(UI.warning)
                    if let retry {
                        Button("Retry", action: retry).buttonStyle(PillButtonStyle(compact: true))
                    } else {
                        Text("Preview failed").font(UI.small).foregroundStyle(UI.faint)
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func placeholder(_ s: String, _ aspect: Double) -> some View {
        Text(s).font(UI.small).foregroundStyle(UI.faint)
            .frame(maxWidth: .infinity).aspectRatio(aspect, contentMode: .fit)
            .background(RoundedRectangle(cornerRadius: 4).fill(UI.field))
    }

    static func aspect(_ doc: EditorDocument, scene: Scene? = nil) -> Double {
        let s = scene?.size ?? doc.project.size
        return s.count == 2 && s[0] > 0 && s[1] > 0 ? Double(s[0]) / Double(s[1]) : 16 / 9
    }
}

/// Keep the whole composition intact. If just one short line falls below
/// reading size, show a close-up from that same frame alongside the zoom icon.
private struct LookTypeDetail: View {
    let scene: Scene
    let project: Project
    let time: Double
    let image: CGImage
    @State private var available: CGFloat = 0
    @State private var bounds: [CGRect] = []

    var body: some View {
        HStack(spacing: 6) {
            if let detail {
                Image(systemName: "plus.magnifyingglass").font(UI.small).foregroundStyle(UI.dim)
                Image(decorative: detail, scale: 1).resizable().interpolation(.high)
                    .aspectRatio(contentMode: .fit).frame(height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            available = $0
        }
        .help("Magnified detail from the frame")
        .task(id: ChoiceFrames.key(scene, time, Double(image.width))) {
            let result: [CGRect] = await withCheckedContinuation { continuation in
                FrameQueue.renderQueue.async { [scene, project, time] in
                    continuation.resume(returning: ContactSheet.textBounds(scene, project: project, time: time))
                }
            }
            if !Task.isCancelled { bounds = result }
        }
    }

    private var detail: CGImage? {
        guard available > 0 else { return nil }
        let (w, h) = project.size(for: scene)
        let small = bounds.filter { $0.height * available / CGFloat(w) < 8 }
        guard small.count == 1, let line = small.first,
            line.width >= line.height, 14 * line.width / line.height + 40 <= available
        else { return nil }
        let padded = line.insetBy(dx: -line.height * 0.75, dy: -line.height * 0.5)
        let scale = CGAffineTransform(scaleX: CGFloat(image.width) / CGFloat(w), y: CGFloat(image.height) / CGFloat(h))
        return image.cropping(to: padded.applying(scale).integral)
    }
}
