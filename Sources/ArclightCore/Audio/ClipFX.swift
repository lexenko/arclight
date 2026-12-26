import CryptoKit
import Foundation

public struct ClipFX: Equatable, Sendable {
    public var pitch = 0.0
    public var rate = 1.0
    public var lowpass: Double?
    public var highpass: Double?
    public var reverb = 0.0
    public var space = "hall"
    public var reverse = false
    public var eq: [Double]?
    public var width: Double?
    public var automation: [(Double, Double)] = []

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pitch == rhs.pitch && lhs.rate == rhs.rate && lhs.lowpass == rhs.lowpass
            && lhs.highpass == rhs.highpass && lhs.reverb == rhs.reverb && lhs.space == rhs.space
            && lhs.reverse == rhs.reverse && lhs.eq == rhs.eq && lhs.width == rhs.width
            && lhs.automation.elementsEqual(rhs.automation, by: ==)
    }

    public static let spaces = ["room", "hall", "plate", "cathedral", "distance"]

    public init?(_ a: AudioRef) {
        if let p = a.pitch, p.isFinite, abs(p) >= 0.01 { pitch = min(24, max(-24, p)) }
        if let r = a.rate, r.isFinite, abs(r - 1) >= 0.005 { rate = min(4, max(0.25, r)) }
        if let f = a.lowpass, f.isFinite, f < 19000 { lowpass = max(40, f) }
        if let f = a.highpass, f.isFinite, f > 20 { highpass = min(12000, f) }
        if let r = a.reverb, r.isFinite, r > 0.005 { reverb = min(1, r) }
        if let s = a.space, Self.spaces.contains(s), s != "distance" || reverb > 0 { space = s }
        reverse = a.reverse == true
        if let g = a.eq, g.count == 3, g.allSatisfy({ $0.isFinite }) {
            let bands = g.map { min(24, max(-24, $0)) }
            if bands.contains(where: { abs($0) >= 0.05 }) { eq = bands }
        }
        if let w = a.width, w.isFinite, abs(w - 1) >= 0.01 { width = min(2, max(0, w)) }
        if let points = a.automation {
            let pairs = points.compactMap { p -> (Double, Double)? in
                guard p.count >= 2, p[0].isFinite, p[1].isFinite else { return nil }
                return (max(0, p[0]), min(8, max(0, p[1])))
            }.sorted { $0.0 < $1.0 }
            if !pairs.isEmpty { automation = pairs }
        }
        if self == Self.none { return nil }
    }

    private init() {}
    private static let none = ClipFX()

    public var tail: Double {
        guard reverb > 0 else { return 0 }
        switch space {
        case "distance": return SourceDistance.tail
        case "room": return 1.0
        case "plate": return 2.0
        case "cathedral": return 6.0
        default: return 3.2
        }
    }

    /// A cache hit must describe the exact effect, including sub-millisecond
    /// automation edits. Rounded display strings can alias different renders.
    var key: String {
        let bands = eq?.map { String($0.bitPattern) }.joined(separator: ",") ?? "-"
        let points = automation.map { "\($0.0.bitPattern):\($0.1.bitPattern)" }.joined(separator: ",")
        let values = [pitch, rate, lowpass, highpass, reverb, width]
        let settings = values.map { $0.map { String($0.bitPattern) } ?? "-" }.joined(separator: ",")
        return "fx2|\(settings)|\(reverse)|\(reverb > 0 ? space : "-")|\(bands)|\(points)"
    }

    public func automationGain(at t: Double) -> Double {
        var next = 0
        return automationGain(at: t, next: &next)
    }

    /// A sequential render advances one cursor across all its blocks. At a
    /// duplicate time, land on the first point and depart from the last.
    func automationGain(at t: Double, next: inout Int) -> Double {
        guard let first = automation.first else { return 1 }
        while next < automation.count {
            if t <= automation[next].0 { break }
            next += 1
        }
        if next == 0 { return first.1 }
        let (t0, g0) = automation[next - 1]
        guard next < automation.count else { return g0 }
        let (t1, g1) = automation[next]
        let x = t1 > t0 ? (t - t0) / (t1 - t0) : 1
        return g0 + (g1 - g0) * x
    }

    public static var cacheFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppPaths.folderName).appendingPathComponent("fx")
    }

    public func processed(_ source: URL) -> URL? {
        guard let revision = AudioFileRevision(source) else { return nil }
        let cacheKey = revision.key + "|" + key
        let hash = SHA256.hash(data: Data(cacheKey.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let base = source.deletingPathExtension().lastPathComponent
        let out = Self.cacheFolder.appendingPathComponent("\(base)-\(hash).caf")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        do {
            try render(source, to: out)
            return out
        } catch { return nil }
    }
}
