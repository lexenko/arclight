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
    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let items = doc.soundRows()
        Canvas { ctx, size in
            for item in items {
                let x = map.x(item.clip.start)
                let box = CGRect(
                    x: x, y: size.height * 0.35, width: max(2, map.x(item.clip.end) - x), height: size.height * 0.3)
                let on = doc.scene.includesSound(item.ref) && item.ref.mute != true
                ctx.fill(
                    Path(roundedRect: box, cornerRadius: 2),
                    with: .color(on ? UI.accent.opacity(0.22) : UI.faint.opacity(0.1)))
            }
        }.frame(width: width, height: TL.soundsRowH + (doc.timelineUI.soundsCollapsed ? 4 : 0))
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
                Menu("\(clips.count) clips") {
                    ForEach(clips.indices, id: \.self) { i in
                        Button(clips[i].id ?? clips[i].src) {
                            select(clips[i]); doc.playing = false; doc.time = max(0, clips[i].offset ?? 0);
                            doc.followPlayhead()
                        }
                    }
                }.menuStyle(.borderlessButton)
            }
        }.padding(.leading, 24).padding(.trailing, 6).frame(height: TL.soundsRowH)
            .background(clips.contains { $0.id != nil && $0.id == doc.selectedSound } ? UI.selected : .clear)
    }
}
