import Foundation

/// Minimal FIT decoder for tests (S06b Decision 12): checks header and file CRC and returns every
/// data message with its little-endian field values. Independent of the encoder (own bitwise CRC).
enum FITTestReader {
    struct Message {
        var global: UInt16
        var fields: [UInt8: UInt64]
    }

    enum Failure: Error { case header, headerCRC, fileCRC, size, undefinedLocal(UInt8), unsupported }

    /// Bitwise CRC-16/ARC (reflected poly 0x8005, init 0) — the FIT CRC.
    static func crc(_ bytes: some Collection<UInt8>) -> UInt16 {
        var crc: UInt16 = 0
        for b in bytes {
            crc ^= UInt16(b)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xA001 : crc >> 1 }
        }
        return crc
    }

    static func read(_ data: Data) throws -> [Message] {
        let b = [UInt8](data)
        guard b.count >= 16, b[0] == 14, Array(b[8..<12]) == Array(".FIT".utf8) else { throw Failure.header }
        guard crc(b[0..<12]) == UInt16(b[12]) | UInt16(b[13]) << 8 else { throw Failure.headerCRC }
        let size = Int(b[4]) | Int(b[5]) << 8 | Int(b[6]) << 16 | Int(b[7]) << 24
        guard b.count == 14 + size + 2 else { throw Failure.size }
        guard crc(b[0..<(14 + size)]) == UInt16(b[14 + size]) | UInt16(b[15 + size]) << 8 else {
            throw Failure.fileCRC
        }
        var definitions: [UInt8: (global: UInt16, fields: [(num: UInt8, size: Int)])] = [:]
        var messages: [Message] = []
        var i = 14
        while i < 14 + size {
            let header = b[i]; i += 1
            guard header & 0x80 == 0, header & 0x20 == 0 else { throw Failure.unsupported }
            let local = header & 0x0F
            if header & 0x40 != 0 {
                guard b[i + 1] == 0 else { throw Failure.unsupported }   // little endian only
                let global = UInt16(b[i + 2]) | UInt16(b[i + 3]) << 8
                let count = Int(b[i + 4]); i += 5
                var fields: [(UInt8, Int)] = []
                for _ in 0..<count { fields.append((b[i], Int(b[i + 1]))); i += 3 }
                definitions[local] = (global, fields)
            } else {
                guard let def = definitions[local] else { throw Failure.undefinedLocal(local) }
                var values: [UInt8: UInt64] = [:]
                for f in def.fields {
                    var v: UInt64 = 0
                    for k in 0..<f.size { v |= UInt64(b[i + k]) << (8 * UInt64(k)) }
                    values[f.num] = v
                    i += f.size
                }
                messages.append(Message(global: def.global, fields: values))
            }
        }
        return messages
    }
}
