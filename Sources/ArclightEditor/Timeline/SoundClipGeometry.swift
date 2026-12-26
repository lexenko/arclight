import ArclightCore
import Foundation

enum SoundClipHit: Equatable {
    case none
    case body
    case trimIn
    case trimOut
    case gain
    case fadeIn
    case fadeOut
}

enum SoundClipGeometry {
    static func box(for placement: SoundClipPlacement, in row: SoundStemRow, map: TimeMap) -> CGRect {
        let slotH = TL.stemLaneH
        let y = row.headerEnd + CGFloat(placement.slot) * slotH
        let a = map.x(placement.clip.start)
        let b = map.x(placement.clip.end)
        return CGRect(x: a, y: y + 1, width: max(b - a, 4), height: max(18, slotH - 2))
    }

    private static let gainInset: CGFloat = 6
    static let trimWidth: CGFloat = 24

    private static func gainHeight(in box: CGRect) -> CGFloat {
        max(6, box.height - gainInset * 2)
    }

    static func gainY(_ gain: Double, in box: CGRect) -> CGFloat {
        box.maxY - gainInset - CGFloat(SoundStemStyle.normalizedGain(gain)) * gainHeight(in: box)
    }

    static func gain(atY y: CGFloat, in box: CGRect) -> Double {
        SoundStemStyle.linearGain(fromNormalized: Double((box.maxY - gainInset - y) / gainHeight(in: box)))
    }

    /// The box can extend beyond the scene. Fade handles follow the visible
    /// ramp endpoint, including when the configured fade is longer than the clip.
    struct Envelope {
        let box: CGRect
        let start: CGFloat
        let end: CGFloat
        let fadeIn: CGFloat
        let fadeOut: CGFloat

        init(_ clip: AudioClip, box: CGRect, map: TimeMap) {
            self.box = box
            start = max(box.minX, map.x(clip.audibleStart))
            end = min(box.maxX, map.x(clip.audibleEnd))
            fadeIn = min(end, max(start, map.x(clip.audibleStart + clip.fadeIn)))
            fadeOut = max(start, min(end, map.x(clip.fadeOutStart)))
        }

        var handles: (leading: CGPoint, trailing: CGPoint)? {
            guard box.width >= 32 else { return nil }
            let y = box.minY + 6
            return (
                CGPoint(x: max(box.minX + 5, min(box.maxX - 10, fadeIn)), y: y),
                CGPoint(x: min(box.maxX - 5, max(box.minX + 10, fadeOut)), y: y)
            )
        }
    }

    /// Resolve hit target in strict priority order: fade handles → trim edges → gain line → body.
    static func hitTest(
        _ point: CGPoint,
        placement: SoundClipPlacement,
        box: CGRect,
        map: TimeMap,
        showHandles: Bool
    ) -> SoundClipHit {
        guard box.insetBy(dx: -5, dy: -2).contains(point) else { return .none }
        let c = placement.clip
        if showHandles, let handles = Envelope(c, box: box, map: map).handles,
            abs(point.y - handles.leading.y) <= 8
        {
            if abs(point.x - handles.leading.x) <= 8 { return .fadeIn }
            if abs(point.x - handles.trailing.x) <= 8 { return .fadeOut }
        }
        if showHandles && box.width >= trimWidth {
            if abs(point.x - box.minX) <= 6 { return .trimIn }
            if abs(point.x - box.maxX) <= 6 { return .trimOut }
        }
        if showHandles && box.width >= 20 {
            let gy = gainY(c.gain, in: box)
            if abs(point.y - gy) <= 5, point.x >= box.minX + 4, point.x <= box.maxX - 4 {
                return .gain
            }
        }
        return box.contains(point) ? .body : .none
    }
}
