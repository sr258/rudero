import Foundation
import Testing
@testable import RowerKit

/// S06 K15: the owner's debug export of a program rowed on the iPad 6 (end of the session,
/// slow rowing at level 4). The console's distance moves in 10 m steps; here one step takes
/// 6–8 s (5:00–6:40 /500 m). The old smoother showed `--:--` whenever a step took more than
/// 5 s, so the live pace flickered and the recorded pace chart had breaks.
struct PaceCaptureTests {
    static let file = "Text-497C-A1C5-32-0.txt"

    /// Received frames of a debug export, oldest first: (time, bytes).
    static func receivedFrames(file: String) throws -> [(at: Duration, bytes: [UInt8])] {
        let url = CaptureTests.dataDirectory.appendingPathComponent(file)
        let text = try String(contentsOf: url, encoding: .utf8)
        var frames: [(at: Duration, bytes: [UInt8])] = []
        for line in text.split(whereSeparator: \.isNewline) {
            // "1482.586 s < 20 30 00 17 …  status …"
            let parts = line.components(separatedBy: " s < ")
            guard parts.count == 2, let seconds = Double(parts[0]) else { continue }
            let hex = parts[1].components(separatedBy: "  ")[0].replacingOccurrences(of: " ", with: "")
            frames.append((.milliseconds(Int((seconds * 1000).rounded())), CaptureTests.bytes(fromHex: hex)))
        }
        return frames.reversed()   // the export lists the newest first
    }

    @Test func paceIsContinuousWhileRowing() throws {
        let frames = try Self.receivedFrames(file: Self.file)
        #expect(frames.count == 96)   // `grep -c " s < "` on the export

        var link = RowerLink()
        var engine: SessionEngine?
        var recorder = WorkoutRecorder()
        var paces: [(second: Int, pace: Duration?)] = []
        var rates: [(second: Int, rate: Int?)] = []
        var lastSecond: Int?

        func tick(_ engine: inout SessionEngine, at: Duration) {
            engine.update(reading: link.reading, connected: true, levelRange: 1...24,
                          kind: .motorised, at: at)
            let snapshot = engine.snapshot(at: at)
            if snapshot.phase == .running { recorder.record(snapshot, kind: .motorised) }
            paces.append((Int(at.components.seconds), snapshot.pace))
            if snapshot.phase == .running { rates.append((Int(at.components.seconds), snapshot.strokeRate)) }
        }

        for frame in frames {
            // The app's 1 s tick between two frames.
            if var running = engine, let lastSecond {
                let second = Int(frame.at.components.seconds)
                for s in stride(from: lastSecond + 1, to: second, by: 1) {
                    tick(&running, at: .seconds(s))
                }
                engine = running
            }
            link.receive(frame.bytes, at: frame.at)
            guard let reading = link.reading else { continue }
            if engine == nil {
                // Start once the stroke counter is known (it comes in every other status).
                guard reading.strokeCount != nil else { continue }
                engine = SessionEngine(target: nil, level: 4, levelRange: 1...24, kind: .motorised,
                                       autoPause: true, reading: reading, at: frame.at)
            }
            if var running = engine {
                tick(&running, at: frame.at)
                engine = running
            }
            lastSecond = Int(frame.at.components.seconds)
        }

        // The session runs from the first stroke (385 at 1488.5 s). Distance steps after that:
        // 1489.6 s (reference after the start), 1495.6 s, 1503.6 s (8 s later), 1510.5 s.
        // Last stroke (393) at 1513.6 s; auto-pause 10 s later.
        let rowing = paces.filter { (1496...1523).contains($0.second) }
        #expect(!rowing.isEmpty)
        for (second, pace) in rowing {
            let value = try #require(pace, "pace missing at \(second) s")
            #expect((Duration.seconds(270)...Duration.seconds(400)).contains(value),
                    "pace \(value) at \(second) s")
        }
        #expect(engine?.phase == .paused(.auto))
        #expect(paces.last?.pace == nil)

        // UC-09 AC4: the stroke rate from the stroke count (real parser, real engine) is shown
        // from the start until 10 s after the last stroke (console value while warming up) and
        // moves calmly (8 strokes in 25 s, about 19 SPM).
        for (second, rate) in rates where (1489...1523).contains(second) {
            let value = try #require(rate, "stroke rate missing at \(second) s")
            #expect((12...30).contains(value), "stroke rate \(value) at \(second) s")
        }
        let shown = rates.compactMap(\.rate)
        #expect(zip(shown, shown.dropFirst()).allSatisfy { abs($0 - $1) <= 5 }, "\(shown)")   // 8 strokes in 25 s: coarse

        // The recorded samples use the same value: no break while rowing.
        let recorded = recorder.samples.filter { $0.t >= 8 }   // 1496.5 s and later
        #expect(!recorded.isEmpty)
        #expect(recorded.allSatisfy { $0.pace != nil })
    }
}
