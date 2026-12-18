#if DEBUG
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// Where the debug backup flow stands (S09 C6).
enum BackupPhase: Equatable {
    case idle
    case exporting
    case exported(BackupService.Export)
    case reading
    case confirming(BackupInfo)
    case restoring

    var isBusy: Bool {
        switch self {
        case .exporting, .reading, .restoring: true
        case .idle, .exported, .confirming: false
        }
    }
}

/// Texts of the backup section. Debug tool: English, verbatim (like the rest of Developer).
enum BackupTexts {
    static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    static func counts(_ info: BackupInfo) -> String {
        "\(info.workouts) workouts (\(info.samples) with samples), \(info.plans) plans, "
            + "\(info.settings) settings · \(size(info.bytes))"
    }

    static func confirmMessage(_ info: BackupInfo) -> String {
        "Replaces all data on this device. Backup from "
            + info.createdAt.formatted(date: .abbreviated, time: .shortened)
            + ": \(counts(info)). Workouts in Apple Health are not changed."
    }

    static func restored(_ info: BackupInfo) -> String {
        "Restored \(info.workouts) workouts, \(info.plans) plans and \(info.settings) settings."
    }
}

/// The backup rows inside Settings → Developer: the app side (store, file pickers, tasks).
struct BackupSection: View {
    @Environment(WorkoutStore.self) private var store
    /// False while a session is active (same rule as Delete all data).
    var canRestore: Bool
    @State private var phase = BackupPhase.idle
    @State private var pending: BackupFile?
    @State private var message: String?
    @State private var importing = false
    @State private var saving = false

    var body: some View {
        content
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): read(url)
                case .failure(let error): message = "The file could not be opened (\(error.localizedDescription))."
                }
            }
            .fileExporter(isPresented: $saving, document: exportedDocument, contentType: .json,
                          defaultFilename: exportedURL?.lastPathComponent) { result in
                if case .failure(let error) = result {
                    message = "Export failed: \(error.localizedDescription)"
                }
            }
    }

    private var content: BackupSectionContent {
        BackupSectionContent(
            phase: phase, canRestore: canRestore, message: message,
            onExport: export, onPickRestore: { importing = true },
            onConfirmRestore: restore,
            onCancelRestore: {
                guard case .confirming = phase else { return }
                pending = nil
                phase = .idle
            },
            onDismissMessage: { message = nil }, onSave: { saving = true })
    }

    private var exportedURL: URL? {
        if case .exported(let export) = phase { export.url } else { nil }
    }

    private var exportedDocument: BackupDocument? {
        exportedURL.map(BackupDocument.init)
    }

    private func export() {
        phase = .exporting
        Task {
            do {
                let result = try await BackupService.export(
                    store: store, defaults: .standard, directory: BackupService.defaultDirectory)
                phase = .exported(result)
                saving = true // one step: the save dialog follows the export at once
            } catch {
                phase = .idle
                message = "Export failed: \(error)"
            }
        }
    }

    private func read(_ url: URL) {
        phase = .reading
        Task {
            do {
                let (file, info) = try await BackupService.read(url: url)
                pending = file
                phase = .confirming(info)
            } catch {
                phase = .idle
                message = "Nothing was changed. \(error)"
            }
        }
    }

    private func restore() {
        guard let file = pending, case .confirming(let info) = phase else { return }
        pending = nil
        phase = .restoring
        Task {
            do {
                try await BackupService.restore(file, store: store, defaults: .standard)
                phase = .idle
                message = BackupTexts.restored(info)
            } catch {
                phase = .idle
                message = "Restore failed. \(error)"
            }
        }
    }
}

/// The exported file for the system save dialog.
struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let url: URL

    init(url: URL) { self.url = url }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url, options: .immediate)
    }
}

/// The backup rows without app dependencies, so the state gallery can show every phase.
struct BackupSectionContent: View {
    var phase: BackupPhase
    var canRestore = true
    /// Result or error of the last action, shown as an alert.
    var message: String?
    var onExport: () -> Void = {}
    var onPickRestore: () -> Void = {}
    var onConfirmRestore: () -> Void = {}
    var onCancelRestore: () -> Void = {}
    var onDismissMessage: () -> Void = {}
    /// Opens the system save dialog for the exported file.
    var onSave: () -> Void = {}

    var body: some View {
        Section {
            Button(action: onExport) { Text(verbatim: phase == .exporting ? "Creating backup…" : "Back up all data…") }
                .disabled(phase.isBusy)
                .accessibilityIdentifier("backup.export")
            if case .exported(let export) = phase {
                LabeledContent {
                    Text(verbatim: BackupTexts.counts(export.info))
                } label: {
                    Text(verbatim: export.url.lastPathComponent)
                }
                Button(action: onSave) { Text(verbatim: "Save again…") }
                    .accessibilityIdentifier("backup.save")
            }
            Button(role: .destructive, action: onPickRestore) { Text(verbatim: "Restore backup…") }
                .disabled(phase.isBusy || !canRestore)
                .accessibilityIdentifier("backup.restore")
            if let busy = busyText {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(verbatim: busy)
                }
            }
        } header: {
            Text(verbatim: "Backup")
        } footer: {
            Text(verbatim: "Debug builds only. Restore replaces all workouts, plans and settings on this device; it checks the whole file first and changes nothing on error. Apple Health is not touched.")
        }
        .alert(Text(verbatim: "Restore backup?"), isPresented: Binding(
            // The buttons decide; the dismissal after "Replace all data" must not cancel the
            // restore that just started (SwiftUI dismisses after the action runs).
            get: { if case .confirming = phase { true } else { false } },
            set: { _ in })) {
            Button(role: .destructive, action: onConfirmRestore) { Text(verbatim: "Replace all data") }
            Button(role: .cancel, action: onCancelRestore) { Text(verbatim: "Cancel") }
        } message: {
            if case .confirming(let info) = phase { Text(verbatim: BackupTexts.confirmMessage(info)) }
        }
        .alert(Text(verbatim: "Backup"), isPresented: Binding(
            get: { message != nil && !confirming },
            set: { if !$0 { onDismissMessage() } })) {
            Button(action: onDismissMessage) { Text(verbatim: "OK") }
        } message: {
            Text(verbatim: message ?? "")
        }
    }

    private var confirming: Bool {
        if case .confirming = phase { true } else { false }
    }

    private var busyText: String? {
        switch phase {
        case .exporting: "Exporting…"
        case .reading: "Checking the backup…"
        case .restoring: "Restoring…"
        case .idle, .exported, .confirming: nil
        }
    }
}

#Preview("Backup: idle") {
    Form { BackupSectionContent(phase: .idle) }.formStyle(.grouped)
}

#Preview("Backup: exporting") {
    Form { BackupSectionContent(phase: .exporting) }.formStyle(.grouped)
}

#Preview("Backup: exported") {
    Form { BackupSectionContent(phase: .exported(Fixtures.backupExport)) }.formStyle(.grouped)
}

#Preview("Backup: confirm restore") {
    Form { BackupSectionContent(phase: .confirming(Fixtures.backupInfo)) }.formStyle(.grouped)
}

#Preview("Backup: restoring") {
    Form { BackupSectionContent(phase: .restoring) }.formStyle(.grouped)
}

#Preview("Backup: error") {
    Form {
        BackupSectionContent(phase: .idle, message: "Nothing was changed. \(BackupError.unsupportedVersion(2))")
    }.formStyle(.grouped)
}

#Preview("Backup: restore disabled") {
    Form { BackupSectionContent(phase: .idle, canRestore: false) }.formStyle(.grouped)
}
#endif
