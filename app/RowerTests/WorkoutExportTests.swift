import Foundation
import Testing
import RowerKit
import UniformTypeIdentifiers
@testable import Rower

/// The app-side export writer (UC-30 AC1): file name and bytes come from the RowerKit encoders,
/// each export gets its own folder below the given directory.
struct WorkoutExportTests {
    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    private func workout() -> DemoWorkoutGenerator.Workout {
        DemoWorkoutGenerator.examples(now: Date(timeIntervalSince1970: 1_795_000_000)).first { !$0.samples.isEmpty }!
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("WorkoutExportTests-\(UUID().uuidString)")
    }

    @Test(arguments: ExportFormat.allCases)
    func writesTheEncoderOutputUnderTheExportFileName(format: ExportFormat) throws {
        let w = workout()
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try WorkoutExport.write(summary: w.summary, samples: w.samples, format: format,
                                          appName: "Rudero", timeZone: berlin, directory: directory)
        #expect(url.lastPathComponent == ExportFileName.make(appName: "Rudero", startDate: w.summary.startDate,
                                                             format: format, timeZone: berlin))
        #expect(url.pathExtension == format.fileExtension)
        #expect(url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path
                == directory.standardizedFileURL.path)
        let written = try Data(contentsOf: url)
        #expect(written == format.data(summary: w.summary, samples: w.samples, timeZone: berlin))
    }

    @Test(arguments: ExportFormat.allCases)
    func exportsTheCooldownSamples(format: ExportFormat) throws {
        let w = DemoWorkoutGenerator.examples(now: Date(timeIntervalSince1970: 1_795_000_000))
            .first { $0.summary.cooldown != nil }!
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try WorkoutExport.write(summary: w.summary, samples: w.samples, cooldownSamples: w.cooldownSamples,
                                          format: format, appName: "Rudero", timeZone: berlin, directory: directory)
        let written = try Data(contentsOf: url)
        #expect(written == format.data(summary: w.summary, samples: w.samples,
                                       cooldownSamples: w.cooldownSamples, timeZone: berlin))
        #expect(written != format.data(summary: w.summary, samples: w.samples, timeZone: berlin))
    }

    @Test func twoExportsOfTheSameWorkoutDoNotCollide() throws {
        let w = workout()
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try WorkoutExport.write(summary: w.summary, samples: w.samples, format: .csv, directory: directory)
        let second = try WorkoutExport.write(summary: w.summary, samples: w.samples, format: .csv, directory: directory)
        #expect(first != second)
        #expect(first.lastPathComponent == second.lastPathComponent)
        #expect(FileManager.default.fileExists(atPath: second.path))
    }

    @Test func aNewExportRemovesTheEarlierOnes() throws {
        let w = workout()
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try WorkoutExport.write(summary: w.summary, samples: w.samples, format: .csv, directory: directory)
        let second = try WorkoutExport.write(summary: w.summary, samples: w.samples, format: .fit, directory: directory)
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path)
                == [second.deletingLastPathComponent().lastPathComponent])
    }

    @Test func defaultDirectoryIsInTheTemporaryDirectory() {
        #expect(WorkoutExport.exportDirectory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
    }

    @Test func contentTypesMatchTheFileExtensions() {
        #expect(WorkoutExport.contentType(.csv) == .commaSeparatedText)
        for format in ExportFormat.allCases {
            #expect(WorkoutExport.contentType(format).preferredFilenameExtension == format.fileExtension)
        }
    }
}
