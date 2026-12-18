import Foundation
import Testing
@testable import RowerKit

/// Collects element names and the text of selected elements while parsing.
private final class TCXParser: NSObject, XMLParserDelegate {
    var elements: [String] = []
    var texts: [String: [String]] = [:]
    private var current = ""
    private var buffer = ""
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        elements.append(name)
        current = name
        buffer = ""
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { buffer += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == current { texts[name, default: []].append(buffer) }
        current = ""
    }
}

struct TCXExportTests {
    private func parse(_ data: Data) -> TCXParser? {
        let p = TCXParser()
        let xml = XMLParser(data: data)
        xml.delegate = p
        return xml.parse() ? p : nil
    }

    private var output: Data { TCXExport.data(summary: ExportFixture.summary, samples: ExportFixture.samples) }

    @Test func wellFormedWithLapsAndTrackpoints() throws {
        let p = try #require(parse(output))
        #expect(p.elements.filter { $0 == "Lap" }.count == 3)
        #expect(p.elements.filter { $0 == "Trackpoint" }.count == 12)
        #expect(p.texts["Intensity"] == ["Active", "Resting", "Active"])
        #expect(p.texts["TotalTimeSeconds"] == ["4", "4", "4"])
    }

    @Test func timestampsStartAtStartPlusT() throws {
        let p = try #require(parse(output))
        let times = try #require(p.texts["Time"])
        #expect(times.first == "2026-11-22T15:30:01Z")
        #expect(times.last == "2026-11-22T15:30:12Z")
        #expect(p.texts["Id"] == ["2026-11-22T15:30:00Z"])
    }

    @Test func missingHRAndCadenceAreOmitted() throws {
        let samples = [WorkoutSample(t: 1, distance: 2, strokes: 0, calories: 0),
                       WorkoutSample(t: 2, distance: 4, strokes: 1, calories: 0, spm: 0, hr: 90)]
        let p = try #require(parse(TCXExport.data(summary: ExportFixture.summary, samples: samples)))
        #expect(p.elements.filter { $0 == "Trackpoint" }.count == 2)
        #expect(p.elements.filter { $0 == "HeartRateBpm" }.count == 1)
        #expect(p.texts["Cadence"]?.last == "0")   // SPM 0 is written, nil is not
        #expect(p.elements.filter { $0 == "Cadence" }.count == 1)
    }

    @Test func noPowerSpeedOrPosition() throws {
        let p = try #require(parse(output))
        let forbidden = ["Watts", "Speed", "Position", "LatitudeDegrees", "AltitudeMeters", "Extensions"]
        #expect(forbidden.allSatisfy { f in !p.elements.contains { $0.contains(f) } })
    }

    @Test func lapWithoutSamplesHasNoTrack() throws {
        let p = try #require(parse(TCXExport.data(summary: ExportFixture.summary, samples: [])))
        #expect(p.elements.filter { $0 == "Lap" }.count == 1)
        #expect(!p.elements.contains("Track") && !p.elements.contains("Trackpoint"))
    }

    @Test func matchesReferenceFile() throws {
        let expected = try Data(contentsOf: ExportFixture.fixtureURL("reference.tcx"))
        let actual = ExportFormat.tcx.data(summary: ExportFixture.summary, samples: ExportFixture.samples,
                                           timeZone: ExportFixture.timeZone)
        #expect(actual == expected)
    }
}
