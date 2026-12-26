import ArclightCore
import SwiftUI

extension TimelineInk {
    static func drawSoundGuides(
        _ ctx: GraphicsContext, _ size: CGSize, scene: ArclightCore.Scene, map: TimeMap, markerOpacity: Double
    ) {
        let end = map.x(scene.duration)
        drawPastEnd(ctx, size, endX: end)
        drawEndLine(ctx, size, endX: end)
        for marker in scene.markers ?? [] {
            ctx.fill(
                Path(lineRect(map.x(marker.t), width: 1, height: size.height)),
                with: .color(MarkerStyle.color(marker).opacity(markerOpacity)))
        }
    }
}

struct SoundStemCanvas: View {
    let doc: EditorDocument
    let layout: SoundStemLayout
    let map: TimeMap
    let width: CGFloat
    let selectedKey: SoundClipKey?
    let hoverKey: SoundClipKey?
    let drag: SoundClipDrag?
    let preview: (key: SoundClipKey, event: PhraseTimeline.Event)?
    @State private var overviewCache = SoundStemOverview.Cache()

    var body: some View {
        let showAutomation = doc.soundStudio.showsAutomation
        let solo = doc.soundStudio.soloStem
        let passage = doc.moment.pinnedPassage ?? doc.timelineUI.passageDraft ?? doc.soundStudio.range
        let summaries = layout.rows.filter { !$0.placements.isEmpty }.map { row in
            let input = SoundStemOverview(
                placements: row.placements, gain: doc.stemMix(row.role).effectiveGain,
                offset: map.t(0), pixelsPerSecond: map.pps, width: Int(ceil(width)))
            return (row, overviewCache.columns(for: row.role, input: input))
        }

        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(UI.raised.opacity(0.28)))

            drawBands(ctx, size)
            if let passage {
                let a = map.x(passage.startSeconds)
                let b = map.x(passage.endSeconds)
                let rect = CGRect(x: a, y: 0, width: max(2, b - a), height: size.height)
                ctx.fill(Path(rect), with: .color(UI.focus.opacity(0.13)))
            }

            for (row, columns) in summaries {
                SoundStemOverview.draw(
                    ctx, row: row, columns: columns, map: map,
                    selected: selectedKey, dimmed: solo != nil && solo != row.role)
            }

            drawClips(ctx, size, showAutomation: showAutomation)
            TimelineInk.drawSoundGuides(ctx, size, scene: doc.scene, map: map, markerOpacity: 0.35)
            if let passage {
                for t in [passage.startSeconds, passage.endSeconds] {
                    ctx.fill(
                        Path(TimelineInk.lineRect(map.x(t), width: 1.5, height: size.height)),
                        with: .color(UI.focus))
                }
            }
        }
    }

    private func drawBands(_ ctx: GraphicsContext, _ size: CGSize) {
        for (idx, row) in layout.rows.enumerated() {
            let rowRect = CGRect(x: 0, y: row.yOffset, width: size.width, height: row.height)
            if doc.soundStudio.focusedStem == row.role {
                ctx.fill(Path(rowRect), with: .color(SoundStemStyle.tint(for: row.role).opacity(0.05)))
            }
            if idx > 0 {
                ctx.fill(
                    Path(CGRect(x: 0, y: row.yOffset, width: size.width, height: 1)),
                    with: .color(UI.border.opacity(0.85)))
            }
            if row.placements.isEmpty {
                let room = min(size.width, map.x(doc.scene.duration))
                guard room > 92 else { continue }
                ctx.draw(
                    Text("No \(row.role.title.lowercased()) clips")
                        .font(UI.small).foregroundColor(UI.dim),
                    at: CGPoint(x: 14, y: rowRect.midY), anchor: .leading)
            }
        }
    }

    private func drawClips(_ ctx: GraphicsContext, _ size: CGSize, showAutomation: Bool) {
        for row in layout.rows {
            for p in row.visiblePlacements {
                let top = row.headerEnd + CGFloat(p.slot) * TL.stemLaneH
                ctx.fill(
                    Path(CGRect(x: 0, y: top, width: size.width, height: 1)), with: .color(UI.border.opacity(0.55)))
                let box = SoundClipGeometry.box(for: p, in: row, map: map)
                guard box.maxX > -4, box.minX < width + 4 else { continue }
                let active = drag?.key == p.key ? drag : nil
                SoundClipDrawing(
                    placement: p, box: box, map: map, viewWidth: width,
                    selected: p.key == selectedKey || active != nil, hovered: p.key == hoverKey,
                    activeHit: active?.hit, showAutomation: showAutomation
                ).draw(
                    ctx, liveReadout: active?.readout,
                    preview: preview?.key == p.key ? preview?.event : nil)
            }
        }
    }
}
