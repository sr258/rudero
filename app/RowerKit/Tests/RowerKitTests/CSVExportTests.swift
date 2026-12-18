import Foundation
import Testing
@testable import RowerKit

struct CSVExportTests {
    private func text(_ samples: [WorkoutSample]) -> String {
        String(decoding: CSVExport.data(summary: ExportFixture.summary, samples: samples), as: UTF8.self)
    }

    @Test func headerOnlyWithoutSamples() {
        #expect(text([]) == "elapsed_s,distance_m,strokes,calories_kcal,spm,hr_bpm,hr_source,level,pace_s_per_500m,phase,spm_console,spm_count,cooldown,calories_est_kcal\n")
    }

    @Test func columnOrderAndEmptyFields() {
        let full = WorkoutSample(t: 5, distance: 20, strokes: 4, calories: 2, spm: 24, hr: 130, level: 9,
                                 pace: 118.26, phase: 2, hrSource: .strap, spmConsole: 31, spmCount: 23)
        let sparse = WorkoutSample(t: 6, distance: 21, strokes: 5, calories: 3)
        let lines = text([full, sparse]).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines[1] == "5,20,4,2,24,130,strap,9,118.3,2,31,23,,")
        #expect(lines[2] == "6,21,5,3,,,,,,,,,,")
        #expect(lines[3] == "")   // trailing \n
    }

    @Test func headerHasFourteenColumnsEndingWithEstimate() {
        let cols = CSVExport.header.split(separator: ",")
        #expect(cols.count == 14)
        #expect(cols.suffix(2) == ["cooldown", "calories_est_kcal"])
    }

    @Test func rowerSourceAndPaceRounding() {
        let s = WorkoutSample(t: 1, distance: 0, strokes: 0, calories: 0, hr: 100, pace: 157.96, hrSource: .rower)
        #expect(text([s]).hasSuffix("1,0,0,0,,100,rower,,158.0,,,,,\n"))
    }

    @Test func implausiblePaceGivesEmptyField() {
        for pace in [-1.0, .nan, .infinity, 1e300] {
            let s = WorkoutSample(t: 1, distance: 0, strokes: 0, calories: 0, pace: pace)
            #expect(text([s]).hasSuffix("1,0,0,0,,,,,,,,,,\n"))
        }
    }

    @Test func decimalPointIndependentOfLocale() {
        // The encoder never consults the locale; the default locale is irrelevant by construction.
        let s = WorkoutSample(t: 1, distance: 0, strokes: 0, calories: 0, pace: 120.5)
        let out = text([s])
        #expect(out.contains(",120.5,"))
        #expect(!out.contains("120,5"))
        #expect(String(format: "%.1f", locale: Locale(identifier: "de_DE"), 1.5) == "1,5")  // the trap avoided
    }

    @Test func noBOM() {
        #expect(CSVExport.data(summary: ExportFixture.summary, samples: []).first == UInt8(ascii: "e"))
    }

    @Test func matchesReferenceFile() throws {
        let expected = try Data(contentsOf: ExportFixture.fixtureURL("reference.csv"))
        let actual = ExportFormat.csv.data(summary: ExportFixture.summary, samples: ExportFixture.samples,
                                           timeZone: ExportFixture.timeZone)
        #expect(actual == expected)
    }
}

struct CSVEstimateColumnTests {
    private func lines(_ summary: WorkoutSummary, _ samples: [WorkoutSample],
                       _ cooldown: [WorkoutSample] = []) -> [String] {
        String(decoding: CSVExport.data(summary: summary, samples: samples, cooldownSamples: cooldown),
               as: UTF8.self).split(separator: "\n").map(String.init)
    }

    @Test func columnIsFilledFromSamplesWhenSummaryHasEstimate() {
        var summary = ExportFixture.summary
        summary.estimatedCalories = 7
        let a = WorkoutSample(t: 1, distance: 1, strokes: 1, calories: 1, caloriesEstimate: 3)
        let b = WorkoutSample(t: 2, distance: 2, strokes: 2, calories: 2)
        let out = lines(summary, [a, b])
        #expect(out[1].hasSuffix(",,3"))
        #expect(out[2].hasSuffix(",,"))   // missing ce stays empty
    }

    @Test func columnIsEmptyWithoutSummaryEstimate() {
        let a = WorkoutSample(t: 1, distance: 1, strokes: 1, calories: 1, caloriesEstimate: 3)
        #expect(lines(ExportFixture.summary, [a])[1].hasSuffix(",,"))
    }

    @Test func cooldownRowsContinueFromTheWorkoutEstimate() {
        var summary = ExportFixture.summary
        summary.estimatedCalories = 5
        summary.cooldown = CooldownSummary(elapsed: .seconds(1), distanceMeters: 1, strokes: 1, calories: 1,
                                           estimatedCalories: 2)
        let w = WorkoutSample(t: 1, distance: 1, strokes: 1, calories: 1, caloriesEstimate: 5)
        let c = WorkoutSample(t: 1, distance: 1, strokes: 1, calories: 1, caloriesEstimate: 2)
        let out = lines(summary, [w], [c])
        #expect(out[2].hasSuffix(",1,7"))
    }
}
