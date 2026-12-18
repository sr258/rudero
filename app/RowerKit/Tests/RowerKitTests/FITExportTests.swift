import Foundation
import Testing
@testable import RowerKit

struct FITExportTests {
    // Global message numbers (Profile.xlsx).
    private let fileID: UInt16 = 0, session: UInt16 = 18, lap: UInt16 = 19, record: UInt16 = 20
    private let event: UInt16 = 21, activity: UInt16 = 34

    private var output: Data {
        FITExport.data(summary: ExportFixture.summary, samples: ExportFixture.samples,
                       timeZone: ExportFixture.timeZone)
    }

    private var startFIT: UInt64 { UInt64(ExportFixture.start.timeIntervalSince1970) - 631_065_600 }

    @Test func crcMatchesSpecExample() {
        #expect(FITCRC.compute(Array("123456789".utf8)) == 0xBB3D)
        #expect(FITTestReader.crc(Array("123456789".utf8)) == 0xBB3D)
    }

    @Test func headerAndCRCsAreValid() throws {
        let bytes = [UInt8](output)
        #expect(bytes[0] == 14 && bytes[1] == 0x20)
        #expect(UInt16(bytes[2]) | UInt16(bytes[3]) << 8 == 21158)
        _ = try FITTestReader.read(output)   // throws on header/file CRC or size mismatch
        var corrupted = bytes
        corrupted[20] ^= 0xFF
        #expect(throws: FITTestReader.Failure.self) { try FITTestReader.read(Data(corrupted)) }
    }

    @Test func messageOrder() throws {
        let globals = try FITTestReader.read(output).map(\.global)
        let expected = [fileID, event] + Array(repeating: record, count: 12) + [event, lap, lap, lap, session, activity]
        #expect(globals == expected)
    }

    @Test func fileIDAndEvents() throws {
        let m = try FITTestReader.read(output)
        #expect(m[0].fields == [0: 4, 1: 255, 2: 0, 4: startFIT])
        #expect(m[1].fields == [253: startFIT, 0: 0, 1: 0])
        #expect(m[14].fields == [253: startFIT + 12, 0: 0, 1: 4])
    }

    @Test func recordsCarryTimeDistanceHRAndCadence() throws {
        let records = try FITTestReader.read(output).filter { $0.global == record }
        #expect(records.count == ExportFixture.samples.count)
        for (r, s) in zip(records, ExportFixture.samples) {
            #expect(r.fields[253] == startFIT + UInt64(s.t))
            #expect(r.fields[5] == UInt64(s.distance * 100))
            #expect(r.fields[3] == s.hr.map(UInt64.init) ?? 0xFF)
            #expect(r.fields[4] == s.spm.map(UInt64.init) ?? 0xFF)
        }
        #expect(records[2].fields[3] == 0xFF)   // sample 3 has no HR
        #expect(records[5].fields[4] == 0)      // SPM 0 is a value, not invalid
        // No power, speed or position (UC-30 AC7): only these four fields.
        #expect(records.allSatisfy { Set($0.fields.keys) == [253, 5, 3, 4] })
    }

    @Test func lapsMatchExportLaps() throws {
        let laps = try FITTestReader.read(output).filter { $0.global == lap }
        let expected = ExportLaps.make(summary: ExportFixture.summary, samples: ExportFixture.samples)
        #expect(laps.count == expected.count)
        for (i, (l, e)) in zip(laps, expected).enumerated() {
            #expect(l.fields[254] == UInt64(i))
            #expect(l.fields[2] == startFIT + UInt64(e.startOffset))
            #expect(l.fields[253] == startFIT + UInt64(e.startOffset + e.seconds))
            #expect(l.fields[7] == UInt64(e.seconds * 1000))
            #expect(l.fields[8] == UInt64(e.seconds * 1000))
            #expect(l.fields[9] == UInt64(e.meters * 100))
            #expect(l.fields[10] == UInt64(e.strokes))
            #expect(l.fields[11] == UInt64(e.calories))
            #expect(l.fields[15] == e.averageHR.map(UInt64.init) ?? 0xFF)
            #expect(l.fields[16] == e.maxHR.map(UInt64.init) ?? 0xFF)
            #expect(l.fields[17] == e.averageSPM.map(UInt64.init) ?? 0xFF)
            #expect(l.fields[18] == e.maxSPM.map(UInt64.init) ?? 0xFF)
            #expect(l.fields[23] == (e.isRest ? 1 : 0))
            #expect(l.fields[0] == 9 && l.fields[1] == 1)
            #expect(l.fields[25] == 15 && l.fields[39] == 14)
        }
        #expect(laps.map { $0.fields[23] } == [0, 1, 0])
    }

    @Test func sessionTotalsEqualSummary() throws {
        let s = try #require(try FITTestReader.read(output).first { $0.global == session })
        let sum = ExportFixture.summary
        #expect(s.fields[5] == 15 && s.fields[6] == 14)
        #expect(s.fields[2] == startFIT && s.fields[253] == startFIT + 12)
        #expect(s.fields[7] == 12_000 && s.fields[8] == 12_000)
        #expect(s.fields[9] == UInt64(sum.distanceMeters * 100))
        #expect(s.fields[10] == UInt64(sum.strokes))
        #expect(s.fields[11] == UInt64(sum.calories))
        #expect(s.fields[16] == 135 && s.fields[17] == 144)
        #expect(s.fields[18] == 22 && s.fields[19] == 26)
        #expect(s.fields[25] == 0 && s.fields[26] == 3)
        #expect(s.fields[0] == 8 && s.fields[1] == 1 && s.fields[254] == 0)
    }

    @Test func activityLocalTimestampUsesTimeZoneOffset() throws {
        func activityFields(_ zone: TimeZone) throws -> [UInt8: UInt64] {
            let data = FITExport.data(summary: ExportFixture.summary, samples: ExportFixture.samples, timeZone: zone)
            return try #require(try FITTestReader.read(data).last { $0.global == activity }).fields
        }
        let berlin = try activityFields(ExportFixture.timeZone)
        let utc = try activityFields(TimeZone(identifier: "UTC")!)
        #expect(utc[5] == startFIT + 12)
        #expect(berlin[5] == startFIT + 12 + 3600)   // CET in November
        #expect(berlin[253] == utc[253])
        #expect(berlin[0] == 12_000 && berlin[1] == 1 && berlin[2] == 0 && berlin[3] == 26 && berlin[4] == 1)
    }

    @Test func withoutSamplesOneLapFromSummaryAndNoRecords() throws {
        let m = try FITTestReader.read(FITExport.data(summary: ExportFixture.summary, samples: [],
                                                      timeZone: ExportFixture.timeZone))
        #expect(m.map(\.global) == [fileID, event, event, lap, session, activity])
        let l = try #require(m.first { $0.global == lap })
        #expect(l.fields[7] == 12_000 && l.fields[10] == 24 && l.fields[11] == 12)
    }

    @Test func missingSummaryHRIsInvalid() throws {
        var summary = ExportFixture.summary
        summary.averageHR = nil
        summary.maxHR = nil
        let samples = ExportFixture.samples.map { s in var s = s; s.hr = nil; return s }
        let m = try FITTestReader.read(FITExport.data(summary: summary, samples: samples, timeZone: ExportFixture.timeZone))
        #expect(m.filter { $0.global == record }.allSatisfy { $0.fields[3] == 0xFF })
        let s = try #require(m.first { $0.global == session })
        #expect(s.fields[16] == 0xFF && s.fields[17] == 0xFF)
    }

    @Test func extremeValuesAreClampedBelowInvalidMarkers() throws {
        var summary = ExportFixture.summary
        summary.elapsed = .milliseconds(12_345)
        summary.maxHR = 300
        summary.calories = 70_000
        let samples = [
            WorkoutSample(t: 1, distance: -5, strokes: 1, calories: 0, spm: 255, hr: 300),
            WorkoutSample(t: 2, distance: 50_000_000, strokes: 2, calories: 1, spm: -1, hr: 254),
        ]
        let m = try FITTestReader.read(FITExport.data(summary: summary, samples: samples, timeZone: ExportFixture.timeZone))
        let records = m.filter { $0.global == record }
        #expect(records[0].fields[5] == 0 && records[0].fields[4] == 254 && records[0].fields[3] == 254)
        #expect(records[1].fields[5] == 0xFFFF_FFFE && records[1].fields[4] == 0 && records[1].fields[3] == 254)
        let s = try #require(m.first { $0.global == session })
        #expect(s.fields[7] == 12_345 && s.fields[17] == 254 && s.fields[11] == 0xFFFE)
        #expect(s.fields[253] == startFIT + 12)   // end = whole elapsed seconds
    }

    @Test func matchesReferenceFile() throws {
        let expected = try Data(contentsOf: ExportFixture.fixtureURL("reference.fit"))
        let actual = ExportFormat.fit.data(summary: ExportFixture.summary, samples: ExportFixture.samples,
                                           timeZone: ExportFixture.timeZone)
        #expect(actual == expected)
    }
}
