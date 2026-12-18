/// Cardiofit frame checksum: sum of all bytes modulo 256.
public enum Checksum {
    public static func compute<C: Collection>(_ bytes: C) -> UInt8 where C.Element == UInt8 {
        bytes.reduce(0) { $0 &+ $1 }
    }
}
