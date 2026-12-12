import Foundation

public enum SafeNumber {
    public static let maxCanvas = 16384
    public static let maxFPS = 1000.0
    public static let maxDuration = 86400.0
    public static let maxScale = 16.0
    public static let maxCount = Int(Int32.max)

    public static func int(_ d: Double, _ what: String, in range: ClosedRange<Int>) throws -> Int {
        guard d.isFinite, d >= Double(range.lowerBound), d < Double(range.upperBound) + 1 else {
            throw ModelError.invalid("\(what) must be a number from \(range.lowerBound) to \(range.upperBound)")
        }
        return Int(d)
    }

    public static func clampedInt(_ d: Double, _ what: String, to range: ClosedRange<Int>) throws -> Int {
        guard d.isFinite else { throw ModelError.invalid("\(what) must be a finite number") }
        if d <= Double(range.lowerBound) { return range.lowerBound }
        if d >= Double(range.upperBound) { return range.upperBound }
        return Int(d)
    }

    public static func positive(_ d: Double, _ what: String, max: Double) throws -> Double {
        guard d.isFinite, d > 0, d <= max else {
            throw ModelError.invalid("\(what) must be a number above 0 and at most \(describe(max))")
        }
        return d
    }

    public static func describe(_ d: Double) -> String {
        Int(exactly: d).map(String.init) ?? String(format: "%g", d)
    }
}
