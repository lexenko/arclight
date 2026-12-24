import ArclightCore
import SwiftUI

extension AudioRef {
    mutating func trimEdge(of clip: AudioClip, leading: Bool, to time: Double, fps: Double) {
        let minimum = min(1 / fps, max(0, clip.end - clip.start))
        if leading {
            let start = clip.trimmedStart(to: time, minLength: minimum)
            offset = start.offset
            trim = max(0, start.trim)
            if clip.length != nil { length = max(minimum, clip.end - start.offset) }
        } else {
            length = min(clip.fileDuration - clip.trim, max(minimum, time - clip.start))
            if let length, length <= 0 { self.length = nil }
        }
    }
}

struct SoundOverview: View {
    let doc: EditorDocument
    let width: CGFloat
    @State private var loads = 0
    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let _ = loads
        let items = doc.soundRows()
        Canvas { ctx, size in
            // A peak overview for navigation. Take the maximum at each pixel so a
            // long stack of overlapping clips never piles up into an opaque block.
            var bins = [CGFloat](repeating: 0, count: max(1, Int(size.width.rounded(.up))))
            for item in items where doc.scene.includesSound(item.ref) && item.ref.mute != true {
                let c = item.clip
                let lo = max(0, Int(map.x(c.start).rounded(.down)))
                let hi = min(bins.count, Int(map.x(c.end).rounded(.up)))
                guard hi > lo, c.fileDuration > 0 else { continue }
                for i in lo..<hi {
                    let t = map.t(CGFloat(i))
                    guard let peaks = item.peaks, !peaks.isEmpty else { bins[i] = max(0.1, bins[i]); continue }
                    let k = Double(peaks.count) / c.fileDuration
                    let a = max(0, Int(c.filePosition(at: t) * k))
                    let b = min(peaks.count, max(a + 1, Int(c.filePosition(at: map.t(CGFloat(i + 1))) * k)))
                    guard a < b else { continue }
                    let amp = CGFloat(peaks[a..<b].max() ?? 0) * c.envelope(at: max(t, c.start))
                    bins[i] = max(bins[i], min(1, amp))
                }
            }
            var wave = Path()
            for (i, v) in bins.enumerated() where v > 0 {
                let h = max(1, v.squareRoot() * size.height * 0.38)
                wave.move(to: CGPoint(x: CGFloat(i) + 0.5, y: size.height / 2 - h))
                wave.addLine(to: CGPoint(x: CGFloat(i) + 0.5, y: size.height / 2 + h))
            }
            ctx.stroke(wave, with: .color(UI.dim), lineWidth: 1)
            let end = map.x(doc.scene.duration)
            TimelineInk.drawPastEnd(ctx, size, endX: end)
            TimelineInk.drawEndLine(ctx, size, endX: end)
        }.frame(width: width, height: TL.soundsRowH + (doc.timelineUI.soundsCollapsed ? 4 : 0))
            .onReceive(NotificationCenter.default.publisher(for: AudioFileCache.loaded)) { _ in loads += 1 }
            .overlay(TimelineInk.Playhead(clock: doc.clock, map: map)).clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged {
                    doc.scrub(to: map.t($0.location.x), tolerance: map.snapTolerance)
                }.onEnded { _ in doc.publishTime() })
    }
}

struct SoundRowLabel: View {
    let doc: EditorDocument
    let clips: [AudioRef]
    private func select(_ ref: AudioRef) {
        doc.selection = nil; doc.multiSelection = []
        doc.selectedSound = ref.id
    }
    var body: some View {
        HStack(spacing: 4) {
            if let ref = clips.first, clips.count == 1, let id = ref.id {
                Button {
                    select(ref)
                } label: {
                    Text(id).font(UI.small).foregroundStyle(doc.selectedSound == id ? UI.text : UI.dim)
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help(ref.src)
                IconButton(symbol: "headphones", help: "Solo this sound for playback", active: doc.soloSound == id) {
                    select(ref)
                    doc.soloSound = doc.soloSound == id ? nil : id
                }
                IconButton(
                    symbol: ref.mute == true ? "speaker.slash" : "speaker.wave.1",
                    help: "Mute this sound in playback and export", active: ref.mute == true
                ) {
                    doc.apply([["op": "sound", "id": .string(id), "mute": ref.mute == true ? .null : true]])
                }
            } else if !clips.isEmpty {
                let active = clips.first { $0.id != nil && $0.id == doc.selectedSound }
                TimelineMenu(title: active?.id ?? "\(clips.count) clips", stretch: true) { dismiss in
                    PopoverMenuSection("\(clips.count) clips")
                    ForEach(clips.sorted { ($0.offset ?? 0) < ($1.offset ?? 0) }, id: \.id) { ref in
                        PopoverMenuRow(
                            title: ref.id ?? ref.src, trailing: TransportBar.timecode(max(0, ref.offset ?? 0)),
                            checked: ref.id != nil && ref.id == doc.selectedSound
                        ) {
                            dismiss()
                            select(ref)
                            doc.playing = false
                            doc.time = doc.clampedTime(max(0, ref.offset ?? 0))
                            doc.followPlayhead()
                        }
                    }
                }
            }
        }.padding(.leading, 24).padding(.trailing, 6).frame(height: TL.soundsRowH)
            .background(clips.contains { $0.id != nil && $0.id == doc.selectedSound } ? UI.selected : .clear)
    }
}
