import ArclightCore
import Combine
import SwiftUI

/// A placement captures its peak array by value. Invalidate the layout that
/// produced it when a long file finishes loading, even if another lane requested it.
@Observable final class StemPeakUpdates {
    static let shared = StemPeakUpdates()
    private(set) var generation = 0
    @ObservationIgnored private var subscription: AnyCancellable?

    private init() {
        subscription = NotificationCenter.default.publisher(for: AudioFileCache.loaded)
            .sink { [weak self] _ in self?.generation += 1 }
    }
}

struct SoundStemOverview: Equatable {
    let placements: [SoundClipPlacement]
    let gain: Double
    let offset: Double
    let pixelsPerSecond: Double
    let width: Int

    struct Column: Equatable {
        var occupied = false
        var active = 0
        var peak = 0.0
        var onset = false
    }

    /// Peak arrays and durations already belong to SceneAudio's processed
    /// file (including rate/reverse). Applying rate again would shift every seam.
    /// Normalized file peaks show activity, never summed bus levels.
    func columns() -> [Column] {
        var bins = Array(repeating: Column(), count: width)
        for placement in placements {
            let clip = placement.clip
            let start = (clip.audibleStart - offset) * pixelsPerSecond
            let end = (clip.audibleEnd - offset) * pixelsPerSecond
            guard end > start, end > 0, start < Double(width) else { continue }
            let lo = Int(max(0, start))
            let hi = Int(min(Double(width), ceil(end)))
            let active = !placement.isAudiblySuppressed && !placement.isMissingMedia && gain > 0 && clip.gain > 0
            if start >= 0 && active { bins[lo].onset = true }
            for i in lo..<hi {
                bins[i].occupied = true
                guard active else { continue }
                bins[i].active += 1
                guard let peaks = placement.peaks, !peaks.isEmpty else { continue }
                let a = max(clip.audibleStart, offset + Double(i) / pixelsPerSecond)
                let b = min(clip.audibleEnd, offset + Double(i + 1) / pixelsPerSecond)
                let peak = Double(clip.waveformPeak(peaks, from: a, to: b))
                bins[i].peak = max(bins[i].peak, peak * clip.envelope(at: (a + b) / 2) * gain)
            }
        }
        return bins
    }

    /// One viewport per stem. Selection, hover, range and playhead changes
    /// can redraw without walking the audio samples again.
    final class Cache {
        private var entries: [SoundStemRole: (SoundStemOverview, [Column])] = [:]

        func columns(for role: SoundStemRole, input: SoundStemOverview) -> [Column] {
            if let entry = entries[role], entry.0 == input { return entry.1 }
            let result = input.columns()
            entries[role] = (input, result)
            return result
        }
    }

    static func draw(
        _ ctx: GraphicsContext, row: SoundStemRow, columns: [Column], map: TimeMap,
        selected: SoundClipKey?, dimmed: Bool
    ) {
        let tint = SoundStemStyle.tint(for: row.role)
        let top = row.yOffset + 5
        let height = TL.stemRowH - 10
        let mid = top + height * 0.57
        var active = Path(), inactive = Path(), wave = Path(), starts = Path(), depth = Path()
        for (i, bin) in columns.enumerated() where bin.occupied {
            let x = CGFloat(i)
            let rect = CGRect(x: x, y: top, width: 1, height: height)
            guard bin.active > 0 else {
                inactive.addRect(rect)
                continue
            }
            active.addRect(rect)
            let h = min(1, bin.peak).squareRoot() * height * 0.34
            if h > 0 {
                wave.addRect(CGRect(x: x, y: mid - h, width: 1, height: 2 * h))
            }
            let d = min(7, 1 + log2(CGFloat(bin.active)))
            depth.addRect(CGRect(x: x, y: top + 7 - d, width: 1, height: d))
            if bin.onset { starts.addRect(CGRect(x: x, y: top, width: 1, height: 9)) }
        }
        var ink = ctx
        if dimmed { ink.opacity = 0.42 }
        ink.fill(inactive, with: .color(UI.dim.opacity(0.10)))
        ink.fill(active, with: .color(tint.opacity(0.13)))
        ink.fill(depth, with: .color(tint.opacity(0.42)))
        ink.fill(starts, with: .color(tint))
        ink.fill(wave, with: .color(tint.opacity(0.88)))

        guard !row.expanded, let p = row.selection(selected) else { return }
        let left = map.x(p.clip.audibleStart), right = map.x(p.clip.audibleEnd)
        let width = CGFloat(columns.count)
        var title = p.displayName
        if right <= 0 || left >= width {
            let time = TransportBar.timecode(max(0, p.clip.start))
            title = right <= 0 ? "← \(title) · \(time)" : "\(title) · \(time) →"
        } else if right > left {
            let rect = CGRect(x: left, y: top, width: max(2, right - left), height: height)
            let outline = Path(roundedRect: rect, cornerRadius: 3)
            ctx.fill(outline, with: .color(tint.opacity(0.13)))
            ctx.stroke(outline, with: .color(UI.focus), lineWidth: 1.5)
        }
        if let status = p.statusText { title += " · " + status }
        let label = ctx.resolve(Text(title).font(UI.small.weight(.semibold)).foregroundColor(UI.text))
        let w = min(width - 4, label.measure(in: CGSize(width: width, height: 16)).width + 10)
        let box = CGRect(x: max(2, min(left + 2, width - w - 2)), y: top + 2, width: w, height: 16)
        ctx.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(UI.panel.opacity(0.94)))
        ctx.draw(label, in: box.insetBy(dx: 5, dy: 0))
    }
}
