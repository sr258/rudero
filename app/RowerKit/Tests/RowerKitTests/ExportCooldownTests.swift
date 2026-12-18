import Foundation
import Testing
@testable import RowerKit

/// Cooldown in the exports and in Health (S09e Decisions 15 and 16).
struct ExportCooldownTests {
    /// 5 s at level 4, HR 110 down to 102; counters start at 0 like a recorded cooldown.
    static let cooldownSamples: [WorkoutSample] = (1...5).map { t in
        WorkoutSample(t: t, distance: t * 3, strokes: t, calories: t / 2, spm: 16, hr: 112 - 2 * t, level: 4,
                      pace: 160, hrSource: .strap, spmConsole: 16, spmCount: 16)
    }

    static var summary: WorkoutSummary {
        var s = ExportFixture.summary
        s.cooldown = CooldownSummary(elapsed: .seconds(5), distanceMeters: 15, strokes: 5, calories: 2)
        return s
    }

    private let workout = ExportFixture.samples
    private let cooldown = ExportCooldownTests.cooldownSamples
    private var start: Date { ExportFixture.start }

    // MARK: Timeline

    @Test func exportedIsEmptyWithoutCooldownSummary() {
        #expect(CooldownTimeline.exported(summary: ExportFixture.summary, workout: workout, cooldown: cooldown).isEmpty)
    }

    // MARK: Laps

    @Test func lastLapIsTheCooldown() {
        let laps = ExportLaps.make(summary: Self.summary, samples: workout, cooldownSamples: cooldown)
        #expect(laps.count == 4)
        #expect(laps.map(\.isCooldown) == [false, false, false, true])
        let last = laps[3]
        #expect(!last.isRest)
        #expect(last.startOffset == 12 && last.seconds == 5)
        #expect(last.meters == 15 && last.strokes == 5 && last.calories == 2)
        #expect(last.samples.map(\.t) == [13, 14, 15, 16, 17])
        #expect(last.averageHR == 106 && last.maxHR == 110)
        #expect(last.averageSPM == 16 && last.maxSPM == 16)
    }

    @Test func withoutCooldownTheLapsAreUnchanged() {
        let plain = ExportLaps.make(summary: ExportFixture.summary, samples: workout)
        #expect(ExportLaps.make(summary: ExportFixture.summary, samples: workout, cooldownSamples: cooldown) == plain)
        #expect(plain.count == 3 && plain.allSatisfy { !$0.isCooldown })
    }

    // MARK: CSV

    @Test func csvCooldownRowsContinueTimeAndCumulativeValues() {
        let text = String(decoding: CSVExport.data(summary: Self.summary, samples: workout, cooldownSamples: cooldown),
                          as: UTF8.self)
        let lines = text.split(separator: "\n")
        #expect(lines.count == 1 + 12 + 5)
        #expect(lines[0].hasSuffix(",cooldown,calories_est_kcal"))
        #expect(lines[1...12].allSatisfy { $0.hasSuffix(",,") })
        #expect(lines[13...].allSatisfy { $0.hasSuffix(",1,") })
        // Workout totals at t = 12: 40 m, 24 strokes, 12 kcal. Cooldown second 1: +3 m, +1 stroke, +0.
        #expect(lines[13].hasPrefix("13,43,25,12,16,110,strap,4,160.0,,16,16,1"))
        #expect(lines[17].hasPrefix("17,55,29,14,"))
    }

    @Test func csvIgnoresCooldownSamplesWithoutCooldownSummary() {
        let with = CSVExport.data(summary: ExportFixture.summary, samples: workout, cooldownSamples: cooldown)
        #expect(with == CSVExport.data(summary: ExportFixture.summary, samples: workout))
    }

    @Test func csvMatchesReferenceFile() throws {
        let expected = try Data(contentsOf: ExportFixture.fixtureURL("reference-cooldown.csv"))
        let actual = ExportFormat.csv.data(summary: Self.summary, samples: workout, cooldownSamples: cooldown,
                                           timeZone: ExportFixture.timeZone)
        #expect(actual == expected)
    }

    // MARK: TCX

    @Test func tcxCooldownLapIsRestingAndContinues() {
        let xml = String(decoding: TCXExport.data(summary: Self.summary, samples: workout, cooldownSamples: cooldown),
                         as: UTF8.self)
        let laps = xml.components(separatedBy: "<Lap StartTime=").dropFirst()
        #expect(laps.count == 4)
        let last = String(laps.last ?? "")
        #expect(last.contains("<Intensity>Resting</Intensity>"))
        #expect(last.contains("<TotalTimeSeconds>5</TotalTimeSeconds>"))
        #expect(last.contains("<DistanceMeters>15</DistanceMeters>"))   // lap total
        #expect(last.contains("<Time>2026-11-22T15:30:13Z</Time>"))
        #expect(last.contains("<Time>2026-11-22T15:30:17Z</Time>"))
        #expect(last.contains("<DistanceMeters>55</DistanceMeters>"))   // trackpoint, cumulative
        #expect(last.hasPrefix("\"2026-11-22T15:30:12Z\""))
    }

    @Test func tcxWithoutCooldownIsUnchanged() {
        #expect(TCXExport.data(summary: ExportFixture.summary, samples: workout, cooldownSamples: cooldown)
                == TCXExport.data(summary: ExportFixture.summary, samples: workout))
    }

    // MARK: FIT

    private func fit(_ summary: WorkoutSummary) throws -> [FITTestReader.Message] {
        try FITTestReader.read(FITExport.data(summary: summary, samples: workout, cooldownSamples: cooldown,
                                              timeZone: ExportFixture.timeZone))
    }

    @Test func fitCooldownLapRecordsAndSessionTotals() throws {
        let m = try fit(Self.summary)
        let startFIT = UInt64(ExportFixture.start.timeIntervalSince1970) - 631_065_600
        let records = m.filter { $0.global == 20 }
        #expect(records.count == 17)
        #expect(records[12].fields[253] == startFIT + 13)
        #expect(records[12].fields[5] == 4300)           // 43 m, cumulative
        #expect(records[16].fields[5] == 5500)
        let laps = m.filter { $0.global == 19 }
        #expect(laps.map { $0.fields[23] } == [0, 1, 0, 3])
        #expect(laps[3].fields[2] == startFIT + 12)
        #expect(laps[3].fields[7] == 5000 && laps[3].fields[9] == 1500)
        let session = try #require(m.first { $0.global == 18 })
        #expect(session.fields[7] == 17_000 && session.fields[8] == 17_000)
        #expect(session.fields[9] == UInt64(ExportFixture.summary.distanceMeters + 15) * 100)
        #expect(session.fields[10] == 24 + 5)
        #expect(session.fields[11] == 12 + 2)
        #expect(session.fields[26] == 4)
        let stop = m.filter { $0.global == 21 }
        #expect(stop.last?.fields[253] == startFIT + 17)
    }

    @Test func fitWithoutCooldownHasNoCooldownLap() throws {
        let m = try fit(ExportFixture.summary)
        #expect(m.filter { $0.global == 20 }.count == 12)
        #expect(m.filter { $0.global == 19 }.map { $0.fields[23] } == [0, 1, 0])
    }

    // MARK: Health

    @Test func healthEndEnergyDistanceAndHeartRate() {
        let data = HealthWorkoutData.make(summary: Self.summary, samples: workout, cooldownSamples: cooldown)
        #expect(data.end == start.addingTimeInterval(17))
        #expect(data.energyKcal == 14)
        #expect(data.distanceMeters == ExportFixture.summary.distanceMeters + 15)
        #expect(data.heartRates.count == 11 + 5)
        #expect(data.heartRates.last == HeartRatePoint(date: start.addingTimeInterval(17), bpm: 102))
        #expect(data.heartRates[11] == HeartRatePoint(date: start.addingTimeInterval(13), bpm: 110))
    }

    @Test func healthWithoutCooldownIsUnchanged() {
        let plain = HealthWorkoutData.make(summary: ExportFixture.summary, samples: workout)
        #expect(HealthWorkoutData.make(summary: ExportFixture.summary, samples: workout,
                                       cooldownSamples: cooldown) == plain)
        #expect(plain.end == start.addingTimeInterval(12))
    }

    @Test func healthCooldownWithoutSamplesStillExtendsTheWorkout() {
        let data = HealthWorkoutData.make(summary: Self.summary, samples: workout)
        #expect(data.end == start.addingTimeInterval(17) && data.heartRates.count == 11)
    }
}
