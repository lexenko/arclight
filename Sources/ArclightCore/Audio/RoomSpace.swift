import Foundation

/// Shared physical room space for a scene's post-stem-gain stereo send bus.
public struct RoomSpace: Codable, Equatable, Hashable, Sendable {
    public enum Preset: String, Codable, CaseIterable, Hashable, Sendable {
        case intimate
        case room
        case chamber
        case hall
        case cathedral
        case exterior
    }

    public var preset: Preset
    public var mix: Double?
    public var size: Double?
    public var damping: Double?
    public var width: Double?

    public init(
        preset: Preset = .room,
        mix: Double? = nil,
        size: Double? = nil,
        damping: Double? = nil,
        width: Double? = nil
    ) {
        self.preset = preset
        self.mix = mix
        self.size = size
        self.damping = damping
        self.width = width
    }

    enum CodingKeys: String, CodingKey {
        case preset, mix, size, damping, width
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        preset = try c.decodeIfPresent(Preset.self, forKey: .preset) ?? .room
        mix = try c.decodeIfPresent(Double.self, forKey: .mix)
        size = try c.decodeIfPresent(Double.self, forKey: .size)
        damping = try c.decodeIfPresent(Double.self, forKey: .damping)
        width = try c.decodeIfPresent(Double.self, forKey: .width)
    }

    struct Defaults: Sendable {
        let mix: Double
        let size: Double
        let damping: Double
        let width: Double
        let preDelayMs: Double
        let rt60Min: Double
        let rt60Max: Double
        let earlyWeight: Double
        let lateWeight: Double
    }

    var defaults: Defaults {
        switch preset {
        case .intimate:
            return Defaults(
                mix: 0.18, size: 0.22, damping: 0.62, width: 0.72,
                preDelayMs: 6, rt60Min: 0.30, rt60Max: 0.85, earlyWeight: 0.68, lateWeight: 0.36)
        case .room:
            return Defaults(
                mix: 0.24, size: 0.42, damping: 0.50, width: 0.82,
                preDelayMs: 10, rt60Min: 0.45, rt60Max: 1.50, earlyWeight: 0.58, lateWeight: 0.48)
        case .chamber:
            return Defaults(
                mix: 0.28, size: 0.58, damping: 0.42, width: 0.88,
                preDelayMs: 14, rt60Min: 0.70, rt60Max: 2.30, earlyWeight: 0.48, lateWeight: 0.58)
        case .hall:
            return Defaults(
                mix: 0.34, size: 0.76, damping: 0.36, width: 0.94,
                preDelayMs: 22, rt60Min: 1.10, rt60Max: 3.60, earlyWeight: 0.40, lateWeight: 0.68)
        case .cathedral:
            return Defaults(
                mix: 0.42, size: 0.94, damping: 0.28, width: 1.00,
                preDelayMs: 32, rt60Min: 1.80, rt60Max: 5.50, earlyWeight: 0.32, lateWeight: 0.78)
        case .exterior:
            return Defaults(
                mix: 0.16, size: 0.35, damping: 0.72, width: 0.90,
                preDelayMs: 18, rt60Min: 0.25, rt60Max: 0.90, earlyWeight: 0.74, lateWeight: 0.26)
        }
    }

    public var effectiveMix: Double { Self.clamp01(mix ?? defaults.mix) }
    public var effectiveSize: Double { Self.clamp01(size ?? defaults.size) }
    public var effectiveDamping: Double { Self.clamp01(damping ?? defaults.damping) }
    public var effectiveWidth: Double { Self.clamp01(width ?? defaults.width) }

    public func validated() throws -> RoomSpace {
        for (name, value) in [("mix", mix), ("size", size), ("damping", damping), ("width", width)] {
            if let value, !value.isFinite || !(0...1).contains(value) {
                throw ModelError.invalid("room.\(name) must be a finite number in 0…1")
            }
        }
        return self
    }

    private static func clamp01(_ v: Double) -> Double {
        guard v.isFinite else { return 0 }
        return min(1, max(0, v))
    }
}
