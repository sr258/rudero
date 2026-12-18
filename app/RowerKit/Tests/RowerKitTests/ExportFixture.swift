import Foundation
@testable import RowerKit

/// Fixed workout for the export reference files (S06b Decision 10): 3 phases, 12 samples, one
/// sample without HR, console/count rates (first ones empty), one with SPM 0, both HR sources.
enum ExportFixture {
    static let start = Date(timeIntervalSince1970: 1_795_361_400)   // 2026-11-22T15:30:00Z
    static let timeZone = TimeZone(identifier: "Europe/Berlin")!

    /// Cumulative meters: 4 m per work second, 2 m per rest second.
    private static func distance(_ t: Int) -> Int {
        (1...t).reduce(0) { $0 + (((($1 - 1) / 4) % 2 == 1) ? 2 : 4) }
    }

    static let samples: [WorkoutSample] = (1...12).map { t in
        let phase = (t - 1) / 4
        let rest = phase % 2 == 1
        return WorkoutSample(
            t: t, distance: distance(t), strokes: t * 2, calories: t,
            spm: t == 6 ? 0 : (rest ? 16 : 24 + t % 3),
            hr: t == 3 ? nil : 120 + t * 2,
            level: 8, pace: t == 1 ? nil : (rest ? 140.0 : 118.25 + Double(t) * 0.5),
            phase: phase,
            hrSource: t == 3 ? nil : (t <= 6 ? .strap : .rower),
            spmConsole: t == 1 ? nil : 22 + t % 4,
            spmCount: t <= 2 ? nil : 23 + t % 3)
    }

    static let summary = WorkoutSummary(
        id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, startDate: start, target: nil,
        targetReached: false, elapsed: .seconds(12), distanceMeters: distance(12), strokes: 24, calories: 12,
        averagePace: .seconds(125), averageSPM: 22, maxSPM: 26, averageHR: 135, maxHR: 144)

    static func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/export/\(name)")
    }
}
