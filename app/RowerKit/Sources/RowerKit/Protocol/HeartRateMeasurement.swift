/// Standard Bluetooth Heart Rate Measurement characteristic (0x2A37).
public enum HeartRateMeasurement {
    /// Heart rate in bpm; `nil` for no value, 0, or contact supported but not detected.
    public static func parse(_ bytes: [UInt8]) -> Int? {
        guard let flags = bytes.first else { return nil }
        if (flags >> 1) & 0b11 == 0b10 { return nil }
        let value: Int
        if flags & 1 == 1 {
            guard bytes.count >= 3 else { return nil }
            value = Int(bytes[1]) | Int(bytes[2]) << 8
        } else {
            guard bytes.count >= 2 else { return nil }
            value = Int(bytes[1])
        }
        return value > 0 ? value : nil
    }
}
