import ArclightCore
import SwiftUI

struct ProjectPlayerView: View {
    let doc: EditorDocument
    @Bindable var playback: ProjectPlayback
    let export: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label("Project", systemImage: "film.stack").font(UI.font.weight(.semibold))
                Text(doc.project.name).lineLimit(1).foregroundStyle(UI.dim)
                Spacer()
                Button("Edit scene") { doc.closeProject(edit: true) }.buttonStyle(PillButtonStyle())
                    .help("Open the scene under the playhead (Return)")
                Button("Export") {
                    doc.exportJob.which = .joined; export()
                }.buttonStyle(PillButtonStyle(primary: true))
                IconButton(symbol: "xmark", help: "Return to the original scene (Esc)") {
                    doc.closeProject(edit: false)
                }
            }.padding(.leading, 84).padding(.trailing, 12).frame(height: 42).background(UI.panel)
            Hairline()
            ProjectPicture(doc: doc, playback: playback)
            Hairline()
            HStack(spacing: 6) {
                IconButton(symbol: "backward.end.fill", help: "Beginning (Home)") { playback.seek(0) }
                IconButton(symbol: "backward.frame.fill", help: "Previous cut (↑)") { playback.cut(false) }
                IconButton(
                    symbol: playback.playing || playback.waiting ? "pause.fill" : "play.fill",
                    help: "Play or pause (Space)"
                ) { playback.toggle() }
                IconButton(symbol: "forward.frame.fill", help: "Next cut (↓)") { playback.cut(true) }
                IconButton(symbol: "repeat", help: "Loop (⌘L)", active: playback.loop) { playback.loop.toggle() }
                Text(TransportBar.timecode(playback.time) + " / " + TransportBar.timecode(playback.duration)).font(
                    UI.mono
                ).fixedSize()
                if playback.range != nil {
                    Button("Clear range") { playback.range = nil }.buttonStyle(PillButtonStyle(compact: true))
                }
                Spacer()
                if playback.preparing {
                    Text(playback.waiting ? "Mixing before playback…" : "Preparing mix…").font(UI.small)
                }
                if let error = playback.error {
                    Text("Audio unavailable · " + error).lineLimit(1).foregroundStyle(UI.warning).help(error)
                }
                TimelineMenu(title: String(format: "%g×", playback.speed), align: .trailing) { dismiss in
                    ForEach([0.5, 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                        PopoverMenuRow(title: String(format: "%g×", rate), checked: Float(rate) == playback.speed) {
                            dismiss()
                            let running = playback.playing
                            playback.pause(); playback.speed = Float(rate)
                            if running { playback.toggle() }
                        }
                    }
                }.fixedSize()
                Image(systemName: playback.volume == 0 ? "speaker.slash" : "speaker.wave.2")
                Slider(value: $playback.volume, in: 0...1).frame(width: 84).controlSize(.small).accessibilityLabel(
                    "Monitor volume")
            }.padding(.horizontal, 12).frame(height: 42).environment(\.barHitHeight, 36)
            ProjectStrip(playback: playback).frame(height: 104).padding(.horizontal, 16)
            HStack {
                Text(
                    "\(playback.shot.index+1) / \(playback.scenes.count)   ·   "
                        + (playback.active.name ?? playback.active.id)
                )
                .lineLimit(1).foregroundStyle(UI.text)
                Spacer()
                Text("← →  Frame     ↑ ↓  Cut     I O  Range     ↩  Edit scene").foregroundStyle(UI.dim).lineLimit(1)
            }.font(UI.small).padding(.horizontal, 16).frame(height: 32)
        }.foregroundStyle(UI.text)
            .task { await playback.prepare() }
            .onDisappear { playback.close() }
            .onChange(of: doc.libraryVersion) { _, _ in doc.closeProject(edit: false) }
            .onChange(of: doc.scene) { _, _ in doc.closeProject(edit: false) }
            .onChange(of: doc.project) { _, _ in doc.closeProject(edit: false) }
    }
}

private struct ProjectPicture: View {
    let doc: EditorDocument
    let playback: ProjectPlayback
    var body: some View {
        GeometryReader { g in
            let (w, h) = playback.project.size(for: playback.active)
            let canvas = CGSize(width: w, height: h)
            let scale = ViewZoom.fit(canvas: canvas, view: g.size, pad: 12)
            let size = CGSize(width: canvas.width * scale, height: canvas.height * scale)
            MetalCanvas(doc: doc, pixelSize: MetalCanvas.drawableSize(for: size, playing: canvas), overview: playback)
                .frame(width: size.width, height: size.height)
                .position(x: g.size.width / 2, y: g.size.height / 2)
        }.contentShape(Rectangle()).onTapGesture { playback.toggle() }
    }
}

private struct ProjectStrip: View {
    let playback: ProjectPlayback
    var body: some View {
        GeometryReader { g in
            let map = playback.timeline
            let width = g.size.width
            let scale = width / playback.duration
            let current = playback.shot.index
            let duration = playback.duration
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    for i in playback.scenes.indices {
                        let x = Double(map.starts[i]) / map.fps * scale
                        let w = Double(map.counts[i]) / map.fps * scale
                        let box = CGRect(x: x, y: 20, width: max(0, w - 1), height: 38)
                        ctx.fill(
                            Path(roundedRect: box, cornerRadius: 4),
                            with: .color(i == current ? UI.selected : UI.raised))
                        if w > 58 {
                            let scene = playback.scenes[i]
                            var label = ctx
                            label.clip(to: Path(box.insetBy(dx: 6, dy: 1)))
                            label.draw(
                                Text(scene.name ?? scene.id).font(UI.small).foregroundStyle(
                                    i == current ? UI.text : UI.dim), at: CGPoint(x: x + 8, y: 39), anchor: .leading)
                        }
                    }
                    if duration > map.duration {
                        ctx.fill(
                            Path(
                                CGRect(
                                    x: map.duration * scale, y: 20, width: (duration - map.duration) * scale, height: 38
                                )), with: .color(UI.accent.opacity(0.12)))
                    }
                    let count = max(1, Int(width / 100))
                    for n in 0..<count {
                        let t = Double(n) * duration / Double(count)
                        ctx.draw(
                            Text(TransportBar.timecode(t)).font(UI.monoSmall).foregroundStyle(UI.dim),
                            at: CGPoint(x: t * scale, y: 9), anchor: .leading)
                    }
                    ctx.fill(Path(CGRect(x: 0, y: 62, width: width, height: 42)), with: .color(UI.panel))
                    let peaks = playback.peaks
                    if !peaks.isEmpty {
                        var path = Path()
                        for x in 0..<max(1, Int(width)) {
                            let lo = x * peaks.count / max(1, Int(width))
                            let hi = max(lo + 1, (x + 1) * peaks.count / max(1, Int(width)))
                            let amp = min(1, CGFloat(peaks[lo..<hi].max() ?? 0).squareRoot()) * 20
                            path.move(to: CGPoint(x: CGFloat(x), y: 83 - amp))
                            path.addLine(to: CGPoint(x: CGFloat(x), y: 83 + amp))
                        }
                        ctx.stroke(path, with: .color(UI.accent.opacity(0.75)), lineWidth: 1)
                    }
                    if let range = playback.range {
                        ctx.fill(
                            Path(
                                CGRect(
                                    x: range.lowerBound * scale, y: 16,
                                    width: (range.upperBound - range.lowerBound) * scale, height: 88)),
                            with: .color(UI.accent.opacity(0.14)))
                    }
                }
                Rectangle().fill(UI.text).frame(width: 1.5).offset(x: playback.time * scale)
            }.contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 0).onChanged { v in
                    playback.seek(v.location.x / max(0.000001, scale))
                }
            ).accessibilityLabel("Project playhead").accessibilityValue(TransportBar.timecode(playback.time))
        }
    }
}
