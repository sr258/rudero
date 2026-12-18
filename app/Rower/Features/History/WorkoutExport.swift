import RowerKit
import SwiftUI
import UniformTypeIdentifiers

/// Export of one workout (UC-30): encodes with the RowerKit encoders and hands the file to the
/// share sheet (iOS/iPadOS) or the save dialog (macOS). Nothing is sent anywhere by itself.
enum WorkoutExport {
    /// App display name used in the file name.
    static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Rudero"
    }

    /// Directory below which each export gets its own folder (iOS/iPadOS share sheet).
    static var exportDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Export", isDirectory: true)
    }

    static func fileName(summary: WorkoutSummary, format: ExportFormat, appName: String = appName,
                         timeZone: TimeZone = .current) -> String {
        ExportFileName.make(appName: appName, startDate: summary.startDate, format: format, timeZone: timeZone)
    }

    /// Encodes the workout and writes it to `<directory>/<uuid>/<file name>`; returns the file URL.
    /// Earlier exports below `directory` are removed first: only one share sheet is shown at a
    /// time, so they are no longer in use, and the temporary directory does not grow per export.
    static func write(summary: WorkoutSummary, samples: [WorkoutSample], cooldownSamples: [WorkoutSample] = [], source: CalorieSource = .console,
                      format: ExportFormat, appName: String = appName, timeZone: TimeZone = .current,
                      directory: URL = exportDirectory) throws -> URL {
        try? FileManager.default.removeItem(at: directory)
        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(
            fileName(summary: summary, format: format, appName: appName, timeZone: timeZone))
        try format.data(summary: summary, samples: samples, cooldownSamples: cooldownSamples, source: source,
                                timeZone: timeZone).write(to: url, options: .atomic)
        return url
    }

    static func contentType(_ format: ExportFormat) -> UTType {
        switch format {
        case .csv: .commaSeparatedText
        case .tcx: UTType(filenameExtension: "tcx", conformingTo: .xml) ?? .xml
        case .fit: UTType(filenameExtension: "fit", conformingTo: .data) ?? .data
        }
    }
}

/// A written export file, presented in the share sheet.
struct ExportedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The encoded bytes for the macOS save dialog; no temporary file is written.
struct ExportDocument: FileDocument {
    static let readableContentTypes = ExportFormat.allCases.map(WorkoutExport.contentType)
    static let writableContentTypes = ExportFormat.allCases.map(WorkoutExport.contentType)

    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

#if os(iOS)
/// `UIActivityViewController` for a sheet; one path for iPhone and iPad (no popover anchor needed,
/// the controller is the sheet's content).
struct ActivityView: UIViewControllerRepresentable {
    let url: URL
    var onComplete: () -> Void = {}
    /// Called with the activity type and the completion flag when the sheet finishes (backup log).
    var onFinish: ((UIActivity.ActivityType?, Bool) -> Void)?
    /// Called when the controller's view has appeared (backup log).
    var onShown: (() -> Void)?

    /// Reports `viewDidAppear`: the moment the sheet is on screen, not when SwiftUI builds it.
    private final class Controller: UIActivityViewController {
        var onShown: (() -> Void)?
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onShown?()
            onShown = nil
        }
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = Controller(activityItems: [url], applicationActivities: nil)
        controller.onShown = onShown
        let onComplete = onComplete
        let onFinish = onFinish
        controller.completionWithItemsHandler = { type, completed, _, _ in
            onFinish?(type, completed)
            Task { @MainActor in onComplete() }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
