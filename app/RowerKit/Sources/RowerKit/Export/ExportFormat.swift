import Foundation

/// Export file formats (UC-30).
public enum ExportFormat: String, CaseIterable, Sendable {
    case csv, tcx, fit

    public var fileExtension: String { rawValue }

    public func data(summary: WorkoutSummary, samples: [WorkoutSample],
                     cooldownSamples: [WorkoutSample] = [], source: CalorieSource = .console,
                     timeZone: TimeZone = .current) -> Data {
        switch self {
        case .csv: CSVExport.data(summary: summary, samples: samples, cooldownSamples: cooldownSamples)
        case .tcx: TCXExport.data(summary: summary, samples: samples, cooldownSamples: cooldownSamples,
                                  source: source)
        case .fit: FITExport.data(summary: summary, samples: samples, cooldownSamples: cooldownSamples,
                                  source: source, timeZone: timeZone)
        }
    }
}
