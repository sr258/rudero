import Foundation
import Testing
@testable import RowerKit

private func s(_ seconds: Double) -> Duration { .milliseconds(Int(seconds * 1000)) }

/// Rows a constant rate: `spm` strokes per minute, one reading per second, 5 m per stroke.
private func rowing(_ estimate: inout StrokeRateEstimate, spm: Double, from: Int, to: Int,
                    strokes: inout Double) {
    for t in from...to {
        strokes += spm / 60
        estimate.add(strokes: Int(strokes + 1e-9), distanceMeters: Int(strokes + 1e-9) * 5, at: s(Double(t)))
    }
}

struct StrokeRateEstimateTests {
    @Test func constantRateGivesRateAndPace() throws {
        var e = StrokeRateEstimate()
        var strokes = 0.0
        rowing(&e, spm: 20, from: 0, to: 40, strokes: &strokes)
        #expect(e.rate(at: s(40)) == 20)
        // 20 SPM × 5 m = 100 m/min: 5:00 per 500 m.
        let pace = try #require(e.pace(at: s(40)))
        #expect(abs((pace - .seconds(300)) / .seconds(1)) <= 1)
    }

    @Test func stepFrom20To26ReachesAtLeast25Within27Seconds() throws {
        var e = StrokeRateEstimate()
        var strokes = 0.0
        rowing(&e, spm: 20, from: 0, to: 40, strokes: &strokes)
        rowing(&e, spm: 26, from: 41, to: 67, strokes: &strokes)
        let rate = try #require(e.rate(at: s(67)))
        #expect(rate >= 25, "\(rate)")
    }

    @Test func warmUpIsNilAndWarmingUp() {
        var e = StrokeRateEstimate()
        var strokes = 0.0
        rowing(&e, spm: 24, from: 0, to: 4, strokes: &strokes)
        #expect(e.rate(at: s(4)) == nil)
        #expect(e.pace(at: s(4)) == nil)
        #expect(e.isWarmingUp(at: s(4)))
        rowing(&e, spm: 24, from: 5, to: 10, strokes: &strokes)
        #expect(e.rate(at: s(10)) != nil)
        #expect(!e.isWarmingUp(at: s(10)))
    }

    @Test func idleForTenSecondsIsNil() {
        var e = StrokeRateEstimate()
        var strokes = 0.0
        rowing(&e, spm: 24, from: 0, to: 20, strokes: &strokes)
        #expect(e.rate(at: s(20)) != nil)
        #expect(e.rate(at: s(25)) != nil)   // up to 10 s since the last stroke is still shown
        #expect(e.rate(at: s(35)) == nil)
        #expect(e.pace(at: s(35)) == nil)
        #expect(!e.isWarmingUp(at: s(35)))
    }

    @Test func resetForgetsEverything() {
        var e = StrokeRateEstimate()
        var strokes = 0.0
        rowing(&e, spm: 24, from: 0, to: 20, strokes: &strokes)
        e.reset()
        #expect(e == StrokeRateEstimate())
        #expect(e.rate(at: s(21)) == nil)
        #expect(!e.isWarmingUp(at: s(21)))
    }

    @Test func gapWithoutReadingsKeepsValues() throws {
        var e = StrokeRateEstimate()
        var strokes = 0.0
        rowing(&e, spm: 24, from: 0, to: 30, strokes: &strokes)
        let rate = try #require(e.strokesPerMinute(at: s(30)))
        let pace = try #require(e.pace(at: s(30)))
        // 5 s of ticks without readings: nothing is added, the values stay.
        for t in 31...35 {
            #expect(abs(try #require(e.strokesPerMinute(at: s(Double(t)))) - rate) <= 0.5)
            #expect(e.pace(at: s(Double(t))) == pace)
        }
    }

    @Test func atMostOnePointPerSecond() {
        var e = StrokeRateEstimate()
        e.add(strokes: 0, distanceMeters: 0, at: s(0))
        e.add(strokes: 1, distanceMeters: 5, at: s(0.4))
        e.add(strokes: 2, distanceMeters: 10, at: s(0.8))
        var other = StrokeRateEstimate()
        other.add(strokes: 0, distanceMeters: 0, at: s(0))
        #expect(e == other)
    }

    @Test func metersPerStrokeIsFiveBelowAThousandThenMeasured() throws {
        var e = StrokeRateEstimate()
        var strokes = 0.0
        // 24 SPM, shown distance 999 m: 5 m per stroke.
        for t in 0...20 {
            strokes += 0.4
            e.add(strokes: Int(strokes), distanceMeters: 999, at: s(Double(t)))
        }
        let assumed = try #require(e.pace(at: s(20)))
        #expect(abs(assumed / .seconds(1) - 500 / (24.0 / 60 * 5)) < 2)
        // The same rate with 1000 m in 100 strokes: 10 m per stroke, half the pace time.
        e.add(strokes: 100, distanceMeters: 1000, at: s(21))
        let measured = try #require(e.pace(at: s(21)))
        #expect(measured < assumed)
    }

    // MARK: Fixture replay (owner's exports, 1 Hz rows)

    private struct Row { var t: Int; var distance: Int; var strokes: Int }

    private static func rows(_ file: String) throws -> [Row] {
        let url = CaptureTests.dataDirectory.appendingPathComponent(file)
        let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        return lines.dropFirst().compactMap { line in
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count > 2, let t = Int(f[0]), let d = Int(f[1]), let st = Int(f[2]) else { return nil }
            return Row(t: t, distance: d, strokes: st)
        }
    }

    @Test(arguments: ["Rower 2026-12-13 18-45.csv", "Rower 2026-12-08 16-56.csv"])
    func fixtureReplayIsCalmAndConsistent(file: String) throws {
        let rows = try Self.rows(file)
        #expect(rows.count > 300)
        var e = StrokeRateEstimate()
        var steady: [(rate: Int, exact: Double, pace: Duration, increase: Int, metersPerStroke: Double)] = []
        var lastShown: Int?
        var maxJump = 0
        for (i, row) in rows.enumerated() {
            e.add(strokes: row.strokes, distanceMeters: row.distance, at: s(Double(row.t)))
            // Steady: every 10 s of the previous 40 s had a stroke.
            guard i >= 40, rows[i].t - rows[i - 40].t == 40 else { lastShown = nil; continue }
            let steadyNow = (0..<4).allSatisfy { block in
                let end = i - block * 10
                return rows[end].strokes > rows[end - 10].strokes
            }
            guard steadyNow, let rate = e.rate(at: s(Double(row.t))),
                  let exact = e.strokesPerMinute(at: s(Double(row.t))),
                  let pace = e.pace(at: s(Double(row.t))) else { lastShown = nil; continue }
            if let lastShown { maxJump = max(maxJump, abs(rate - lastShown)) }
            lastShown = rate
            let mps = row.distance >= 1000 && row.strokes > 0
                ? (Double(row.distance) / Double(row.strokes) * 10).rounded() / 10 : 5
            steady.append((rate, exact, pace, row.strokes - rows[i - 1].strokes, mps))
        }
        #expect(steady.count > 200, "steady rows: \(steady.count)")
        #expect(maxJump < 2, "largest 1 s change of the rounded rate: \(maxJump)")
        // Mean shown rate against 60 × stroke increase / elapsed seconds of the steady rows.
        let meanShown = Double(steady.map(\.rate).reduce(0, +)) / Double(steady.count)
        let meanReal = 60 * Double(steady.map(\.increase).reduce(0, +)) / Double(steady.count)
        #expect(abs(meanShown - meanReal) <= 1, "shown \(meanShown), real \(meanReal)")
        // Pace from the same estimate as the rate: ±3 s of 500 / (rate / 60 × metres per stroke),
        // with 5 m below 1000 m and the measured ratio after (plan M3; 6000 / rate holds only at
        // exactly 5 m). The measured ratio of these rowers stays near 5 m: within 3 % of
        // 6000 / rate ("pace ≈ 6000 / SPM" for the owner).
        for row in steady {
            let seconds = row.pace / .seconds(1)
            let expected = 500 / (row.exact / 60 * row.metersPerStroke)
            #expect(abs(seconds - expected) <= 3, "pace \(row.pace) vs \(expected)")
            let rule = 6000 / row.exact
            #expect(abs(seconds - rule) <= 0.03 * rule, "pace \(row.pace) vs 6000 / rate \(rule)")
        }
    }
}
