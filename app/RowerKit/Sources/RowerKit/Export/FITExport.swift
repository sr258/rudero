import Foundation

/// FIT activity export of a workout (UC-30 AC5), protocol 2.0, little endian, from the public FIT
/// protocol spec and Profile.xlsx of the FIT SDK. Messages: file_id, timer start event, one record per
/// sample, timer stop_all event, one lap per `ExportLap`, session, activity. Sport rowing / sub-sport
/// indoor rowing. No power, speed or position (AC7).
public enum FITExport {
    /// `FIT_PROFILE_VERSION` of FIT SDK 21.158 (`fit.h`: major 21 × scale 1000 + minor 158).
    static let profileVersion: UInt16 = 21158
    /// 1989-12-31 00:00:00 UTC as Unix time: the FIT epoch.
    static let fitEpoch: TimeInterval = 631_065_600

    public static func data(summary: WorkoutSummary, samples: [WorkoutSample],
                            cooldownSamples: [WorkoutSample] = [], source: CalorieSource = .console,
                            timeZone: TimeZone = .current) -> Data {
        let start = summary.startDate
        let laps = ExportLaps.make(summary: summary, samples: samples, cooldownSamples: cooldownSamples,
                                source: source)
        let records = samples + CooldownTimeline.exported(summary: summary, workout: samples, cooldown: cooldownSamples)
        let cooldown = summary.cooldown
        let elapsed = Int(summary.elapsed.components.seconds) + Int(cooldown?.elapsed.components.seconds ?? 0)
        let lastLapEnd = laps.map { $0.startOffset + $0.seconds }.max() ?? 0
        let endOffset = max(elapsed, lastLapEnd, records.last?.t ?? 0)
        let endDate = start.addingTimeInterval(TimeInterval(endOffset))
        func ts(_ offset: Int) -> UInt64 { timestamp(start.addingTimeInterval(TimeInterval(offset))) }

        var w = FITWriter()
        w.write(local: 0, global: 0, [            // file_id
            .enumeration(0, 4),                    // type: activity
            .uint16(1, 255),                       // manufacturer: development
            .uint16(2, 0),                         // product
            .uint32(4, ts(0)),                     // time_created
        ])
        w.write(local: 1, global: 21, event(timestamp: ts(0), event: 0, type: 0))   // timer start
        for s in records {
            w.write(local: 2, global: 20, [        // record
                .uint32(253, ts(s.t)),
                .uint32(5, scaled(s.distance, 100)),
                .uint8(3, s.hr.map(uint8) ?? FITField.invalid8),
                .uint8(4, s.spm.map(uint8) ?? FITField.invalid8),
            ])
        }
        w.write(local: 1, global: 21, event(timestamp: ts(endOffset), event: 0, type: 4))   // timer stop_all
        for (i, lap) in laps.enumerated() {
            w.write(local: 3, global: 19, [        // lap
                .uint16(254, UInt64(i)),
                .uint32(253, ts(lap.startOffset + lap.seconds)),
                .enumeration(0, 9),                // event: lap
                .enumeration(1, 1),                // event_type: stop
                .uint32(2, ts(lap.startOffset)),
                .uint32(7, scaled(lap.seconds, 1000)),
                .uint32(8, scaled(lap.seconds, 1000)),
                .uint32(9, scaled(lap.meters, 100)),
                .uint32(10, scaled(lap.strokes, 1)),
                .uint16(11, uint16(lap.calories)),
                .uint8(15, lap.averageHR.map(uint8) ?? FITField.invalid8),
                .uint8(16, lap.maxHR.map(uint8) ?? FITField.invalid8),
                .uint8(17, lap.averageSPM.map(uint8) ?? FITField.invalid8),
                .uint8(18, lap.maxSPM.map(uint8) ?? FITField.invalid8),
                .enumeration(23, lap.isCooldown ? 3 : lap.isRest ? 1 : 0),   // intensity: active / rest / cooldown
                .enumeration(25, 15),              // sport: rowing
                .enumeration(39, 14),              // sub_sport: indoor rowing
            ])
        }
        let elapsedMillis = scaledMillis(summary.elapsed + (cooldown?.elapsed ?? .zero))
        w.write(local: 4, global: 18, [            // session
            .uint16(254, 0),
            .uint32(253, ts(endOffset)),
            .enumeration(0, 8),                    // event: session
            .enumeration(1, 1),                    // event_type: stop
            .uint32(2, ts(0)),
            .enumeration(5, 15),                   // sport: rowing
            .enumeration(6, 14),                   // sub_sport: indoor rowing
            .uint32(7, elapsedMillis),
            .uint32(8, elapsedMillis),
            .uint32(9, scaled(summary.distanceMeters + (cooldown?.distanceMeters ?? 0), 100)),
            .uint32(10, scaled(summary.strokes + (cooldown?.strokes ?? 0), 1)),
            .uint16(11, uint16(CalorieDisplay.whole(summary, source: source).kcal)),
            .uint8(16, summary.averageHR.map(uint8) ?? FITField.invalid8),
            .uint8(17, summary.maxHR.map(uint8) ?? FITField.invalid8),
            .uint8(18, summary.averageSPM.map(uint8) ?? FITField.invalid8),
            .uint8(19, summary.maxSPM.map(uint8) ?? FITField.invalid8),
            .uint16(25, 0),                        // first_lap_index
            .uint16(26, UInt64(laps.count)),       // num_laps
        ])
        let localEnd = endDate.addingTimeInterval(TimeInterval(timeZone.secondsFromGMT(for: endDate)))
        w.write(local: 5, global: 34, [            // activity
            .uint32(253, ts(endOffset)),
            .uint32(0, elapsedMillis),
            .uint16(1, 1),                         // num_sessions
            .enumeration(2, 0),                    // type: manual
            .enumeration(3, 26),                   // event: activity
            .enumeration(4, 1),                    // event_type: stop
            .uint32(5, timestamp(localEnd)),       // local_timestamp
        ])
        return w.file(profileVersion: profileVersion)
    }

    private static func event(timestamp: UInt64, event: UInt64, type: UInt64) -> [FITField] {
        [.uint32(253, timestamp), .enumeration(0, event), .enumeration(1, type)]
    }

    /// Seconds since the FIT epoch, clamped to the valid uint32 range.
    static func timestamp(_ date: Date) -> UInt64 {
        let s = (date.timeIntervalSince1970 - fitEpoch).rounded(.down)
        guard s.isFinite, s > 0 else { return 0 }
        return UInt64(min(s, Double(FITField.invalid32 - 1)))
    }

    private static func scaled(_ value: Int, _ scale: Int) -> UInt64 {
        let v = Int64(max(value, 0)).multipliedReportingOverflow(by: Int64(scale))
        return v.overflow ? FITField.invalid32 - 1 : min(UInt64(v.partialValue), FITField.invalid32 - 1)
    }

    private static func scaledMillis(_ d: Duration) -> UInt64 {
        let c = d.components
        let ms = c.seconds * 1000 + c.attoseconds / 1_000_000_000_000_000
        return min(UInt64(max(ms, 0)), FITField.invalid32 - 1)
    }

    /// 0xFF is the invalid value of uint8, so valid values stop at 254.
    private static func uint8(_ v: Int) -> UInt64 { UInt64(min(max(v, 0), 254)) }
    private static func uint16(_ v: Int) -> UInt64 { UInt64(min(max(v, 0), 0xFFFE)) }
}

/// One field of a FIT data message: field definition number, base type, value.
struct FITField {
    static let invalid8: UInt64 = 0xFF
    static let invalid32: UInt64 = 0xFFFF_FFFF

    var number: UInt8
    var baseType: UInt8
    var size: Int
    var value: UInt64

    static func enumeration(_ n: UInt8, _ v: UInt64) -> FITField { FITField(number: n, baseType: 0x00, size: 1, value: v) }
    static func uint8(_ n: UInt8, _ v: UInt64) -> FITField { FITField(number: n, baseType: 0x02, size: 1, value: v) }
    static func uint16(_ n: UInt8, _ v: UInt64) -> FITField { FITField(number: n, baseType: 0x84, size: 2, value: v) }
    static func uint32(_ n: UInt8, _ v: UInt64) -> FITField { FITField(number: n, baseType: 0x86, size: 4, value: v) }
}

/// Writes definition and data messages and frames them with header and CRCs.
struct FITWriter {
    private var body: [UInt8] = []
    private var defined: Set<UInt8> = []

    /// Writes a data message; the definition for `local` is written once, before its first use.
    /// Every message of one local number must have the same field layout.
    mutating func write(local: UInt8, global: UInt16, _ fields: [FITField]) {
        if !defined.contains(local) {
            defined.insert(local)
            body.append(0x40 | local)          // definition message header
            body.append(0)                     // reserved
            body.append(0)                     // architecture: little endian
            append(UInt64(global), size: 2)
            body.append(UInt8(fields.count))
            for f in fields { body += [f.number, UInt8(f.size), f.baseType] }
        }
        body.append(local)                     // data message header
        for f in fields { append(f.value, size: f.size) }
    }

    private mutating func append(_ value: UInt64, size: Int) {
        for i in 0..<size { body.append(UInt8(truncatingIfNeeded: value >> (8 * UInt64(i)))) }
    }

    /// 14-byte header (with header CRC), the messages, and the file CRC.
    func file(profileVersion: UInt16) -> Data {
        var header: [UInt8] = [14, 0x20]       // header size, protocol version 2.0
        header += [UInt8(profileVersion & 0xFF), UInt8(profileVersion >> 8)]
        let size = UInt32(body.count)
        header += (0..<4).map { UInt8(truncatingIfNeeded: size >> (8 * UInt32($0))) }
        header += Array(".FIT".utf8)
        let headerCRC = FITCRC.compute(header)
        header += [UInt8(headerCRC & 0xFF), UInt8(headerCRC >> 8)]
        var bytes = header + body
        let crc = FITCRC.compute(bytes)
        bytes += [UInt8(crc & 0xFF), UInt8(crc >> 8)]
        return Data(bytes)
    }
}

/// FIT CRC-16 (nibble table from the FIT protocol spec; equals CRC-16/ARC).
enum FITCRC {
    private static let table: [UInt16] = [
        0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
        0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
    ]

    static func compute<C: Collection<UInt8>>(_ bytes: C) -> UInt16 {
        var crc: UInt16 = 0
        for byte in bytes {
            var tmp = table[Int(crc & 0xF)]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ tmp ^ table[Int(byte & 0xF)]
            tmp = table[Int(crc & 0xF)]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ tmp ^ table[Int((byte >> 4) & 0xF)]
        }
        return crc
    }
}
