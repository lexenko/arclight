import ArclightCore
import SwiftUI

struct ChoiceVisual: View {
    let doc: EditorDocument
    @ObservedObject var frames: ChoiceFrames
    let visual: ChatChoice.Visual
    let playing: Bool
    var width: Double = 320
    var times: [Double]?

    var body: some View {
        let aspect = Self.aspect(doc)
        Group {
            if let scene = frames.scene(doc, visual.scene) {
                if visual.loop {
                    loop(scene, aspect)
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
                placeholder("Draft no longer exists", aspect)
            }
        }
    }

    private func loop(_ scene: Scene, _ aspect: Double) -> some View {
        let times = ChoiceFrames.loopTimes(scene)
        return SwiftUI.TimelineView(.animation(minimumInterval: 1 / ChoiceFrames.loopFPS, paused: !playing)) { ctx in
            let i =
                playing
                ? Int(ctx.date.timeIntervalSinceReferenceDate * ChoiceFrames.loopFPS) % times.count : times.count / 2
            if playing {
                let imgs = times.map { frames.image(doc, scene, $0, width) }
                let ready = imgs.compactMap { $0 }.count
                let picked = imgs[i] ?? imgs[..<i].reversed().compactMap { $0 }.first ?? imgs.compactMap { $0 }.first
                frame(
                    picked, aspect, failed: frames.isFailed(scene, times[i], width),
                    retry: { frames.retryFrame(scene, times[i], width) }
                )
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

    static func aspect(_ doc: EditorDocument) -> Double {
        let s = doc.project.size
        return s.count == 2 && s[1] > 0 ? Double(s[0]) / Double(s[1]) : 16 / 9
    }
}
