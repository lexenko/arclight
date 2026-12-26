import ArclightCore
import Foundation

/// Every drag update is relative to the original clip, even after a legacy
/// clip acquires an ID or the timeline grows during a move.
struct SoundClipDrag {
    var key: SoundClipKey
    let hit: SoundClipHit
    let baseClip: AudioClip
    let baseBox: CGRect
    var readout: String?

    mutating func update(
        translation: CGSize, location: CGPoint, map: TimeMap, bypassSnap: Bool, doc: EditorDocument
    ) {
        func time(from anchor: Double) -> Double {
            doc.draggedSoundTime(from: anchor, by: translation.width, map: map, bypassSnap: bypassSnap)
        }
        let edit: (inout AudioRef) -> Void
        switch hit {
        case .none: return
        case .body:
            let offset = (time(from: baseClip.start) * 1e6).rounded() / 1e6
            readout = TransportBar.timecode(max(0, offset))
            edit = { $0.offset = abs(offset) < 1e-9 ? nil : offset }
        case .gain:
            let gain = gain(after: translation.height)
            readout = AudioClip.dB(gain)
            edit = { $0.gain = abs(gain - 1) < 1e-6 ? nil : gain }
        case .fadeIn, .fadeOut:
            let leading = hit == .fadeIn
            let position = map.t(location.x)
            let raw = leading ? position - baseClip.audibleStart : baseClip.audibleEnd - position
            let span = max(0, baseClip.audibleEnd - baseClip.audibleStart)
            let unit = bypassSnap ? 1000 : doc.fps
            let duration = (min(max(0, raw), span) * unit).rounded() / unit
            readout = "\(leading ? "In" : "Out") \(Int((duration * 1000).rounded())) ms"
            let field: WritableKeyPath<AudioRef, Double?> = leading ? \.fadeIn : \.fadeOut
            edit = { $0[keyPath: field] = duration < 1e-6 ? nil : duration }
        case .trimIn, .trimOut:
            let leading = hit == .trimIn
            let clip = baseClip
            let position = time(from: leading ? clip.start : clip.end)
            readout = "\(leading ? "In" : "Out") \(TransportBar.timecode(max(0, position)))"
            edit = { $0.trimEdge(of: clip, leading: leading, to: position, fps: doc.fps) }
        }
        key = doc.editSoundClip(key, grow: hit == .body, edit) ?? key
    }

    private func gain(after delta: CGFloat) -> Double {
        let y = SoundClipGeometry.gainY(baseClip.gain, in: baseBox) + delta
        let value = SoundClipGeometry.gain(atY: y, in: baseBox)
        if abs(value - 1) < 0.045 { return 1 }  // Unity detent.
        if value < 0.002 { return 0 }
        return (value * 1000).rounded() / 1000
    }
}
