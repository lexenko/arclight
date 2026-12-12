import CoreGraphics
import Foundation

extension Symbols {
    public static func previewPath(_ id: String, project: URL? = nil) -> CGPath? {
        guard let sprite = sprite(id, project: project), !sprite.fills.isEmpty else { return nil }
        let out = CGMutablePath()
        for f in sprite.fills { out.addPath(f) }
        return out
    }

    public static func previewUsesEvenOdd(_ id: String, project: URL? = nil) -> Bool {
        sprite(id, project: project)?.evenOdd ?? false
    }
}
