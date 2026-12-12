import Foundation

public enum Format {
    public static func number(_ d: Double) -> String { d.rounded() == d ? String(Int(d)) : String(format: "%g", d) }

    public static func bytes(_ n: Int) -> String {
        n < 1024 * 1024 ? "\(max(1, (n + 512) / 1024)) KB" : String(format: "%.1f MB", Double(n) / 1024 / 1024)
    }
}
