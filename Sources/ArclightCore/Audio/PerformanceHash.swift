/// Stable across launches. Plan IDs and per-event seeds use the same integer mixer,
/// with different field separators for their existing on-disk and preview conventions.
struct PerformanceHash {
    private(set) var value: UInt64 = 0xCBF2_9CE4_8422_2325

    mutating func mix(_ integer: Int) {
        value ^= UInt64(bitPattern: Int64(integer))
        value = value &* 0x0000_0100_0000_01B3
        value ^= value >> 29
    }

    mutating func mixBytes(_ text: String) {
        for byte in text.utf8 { mix(Int(byte)) }
    }
}
