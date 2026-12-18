/// Binary-coded decimal helpers for the Cardiofit protocol.
public enum BCD {
    /// Decodes two bytes into four decimal digits (`01 23` -> 123).
    /// Returns `nil` if any nibble is greater than 9.
    public static func decode(_ high: UInt8, _ low: UInt8) -> Int? {
        let nibbles = [high >> 4, high & 0x0F, low >> 4, low & 0x0F]
        var value = 0
        for nibble in nibbles {
            guard nibble <= 9 else { return nil }
            value = value * 10 + Int(nibble)
        }
        return value
    }
}
