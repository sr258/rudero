#if DEBUG
import RowerKit
import SwiftUI

/// Developer screen (S02 Decision 27): everything the device layer knows, plus controls to
/// drive it. Plain developer text (not localised); the log is exportable as text.
struct RowerDebugView: View {
    let device: RowerDeviceState
    let isDemo: Bool
    var onTrigger: (DemoScenario) -> Void = { _ in }
    var onSetDesired: (DesiredState) -> Void = { _ in }
    var onResetTotals: () -> Void = {}

    /// Wall-clock time at which the newest received frame (any kind) appeared in the log.
    @State private var lastFrameAt: Date?

    var body: some View {
        Form {
            Section(header: Text(verbatim: "Connection")) {
                row("State", describe(device.connection))
                row("Demo", isDemo ? "yes" : "no")
                row("Device info", infoText)
                row("Last command", device.lastCommand.map { hex($0) } ?? "-")
            }
            Section(header: Text(verbatim: "Latest reading")) {
                if let r = device.reading {
                    row("SPM", text(r.strokeRate))
                    row("Strokes (console)", text(r.strokeCount))
                    row("Distance (m)", text(r.distanceMeters))
                    row("kcal", text(r.calories))
                    row("Rower HR", text(r.gripHeartRate))
                    row("Console run state", r.consoleRunState.map { "\($0)" } ?? "-")
                    row("Console level", text(r.consoleLevel))
                    row("Level changed", r.levelChangedAtConsole ? "yes" : "no")
                } else {
                    Text(verbatim: "No data")
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    row("Seconds since last received frame", secondsSince(context.date))
                }
            }
            Section(header: Text(verbatim: "Totals")) {
                let totals = device.reading?.totals
                row("Strokes", totals.map { "\($0.strokes)" } ?? "-")
                row("Distance (m)", totals.map { "\($0.distanceMeters)" } ?? "-")
                row("kcal", totals.map { "\($0.calories)" } ?? "-")
                Button { onResetTotals() } label: { Text(verbatim: "Reset totals") }
            }
            Section(header: Text(verbatim: "Controls")) {
                Picker(selection: runState) {
                    Text(verbatim: "Stop").tag(RunState.stopped)
                    Text(verbatim: "Pause").tag(RunState.paused)
                    Text(verbatim: "Running").tag(RunState.running)
                } label: {
                    Text(verbatim: "Run state")
                }
                .pickerStyle(.segmented)
                if device.effectiveInfo.kind == .motorised {
                    let range = device.effectiveInfo.levelRange
                    Stepper(value: level, in: range) {
                        Text(verbatim: "Level \(device.desired.level)")
                    }
                }
                if isDemo {
                    Menu {
                        ForEach(DemoScenario.allCases, id: \.self) { scenario in
                            Button { onTrigger(scenario) } label: { Text(verbatim: "\(scenario)") }
                        }
                    } label: {
                        Text(verbatim: "Trigger scenario")
                    }
                }
            }
            Section {
                ShareLink(item: exportText) { Text(verbatim: "Export log") }
                if device.frameLog.isEmpty {
                    Text(verbatim: "Log is empty")
                }
                ForEach(device.frameLog) { entry in
                    VStack(alignment: .leading) {
                        Text(verbatim: "\(entry.direction == .sent ? ">" : "<") \(entry.hex)")
                        Text(verbatim: "\(entry.at.formatted(.units(allowed: [.seconds, .milliseconds]))) \(entry.summary)")
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(.caption, design: .monospaced))
                }
            } header: {
                Text(verbatim: "Frame log (newest first)")
            }
        }
        .navigationTitle(Text(verbatim: "Rower debug"))
        // Keyed on the log, not on `reading`: device info and unknown frames count too, and
        // `resetTotals()` / `forgetDevice` change `reading` without a frame arriving.
        .onChange(of: newestReceivedID) { _, id in lastFrameAt = id == nil ? nil : Date() }
    }

    private var newestReceivedID: Int? {
        device.frameLog.first { $0.direction == .received }?.id
    }

    private var runState: Binding<RunState> {
        Binding(get: { device.desired.runState }, set: {
            var desired = device.desired
            desired.runState = $0
            onSetDesired(desired)
        })
    }

    private var level: Binding<Int> {
        Binding(get: { device.desired.level }, set: {
            var desired = device.desired
            desired.level = $0
            onSetDesired(desired)
        })
    }

    private var infoText: String {
        let info = device.effectiveInfo
        let source = device.deviceInfo == nil ? "assumed" : "received"
        let kind = info.kind == .manual ? "manual" : "motorised"
        let units = info.isMetric ? "metric" : "imperial"
        return "\(source), type 0x\(String(format: "%02X", info.typeCode)), \(kind), levels \(info.levelRange.lowerBound)-\(info.levelRange.upperBound), \(units)"
    }

    private func secondsSince(_ date: Date) -> String {
        guard let lastFrameAt else { return "-" }
        return "\(max(0, Int(date.timeIntervalSince(lastFrameAt))))"
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value).font(.system(.body, design: .monospaced))
        } label: {
            Text(verbatim: title)
        }
    }

    private func text(_ value: Int?) -> String { value.map(String.init) ?? "-" }

    private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }

    private func describe(_ state: ConnectionState) -> String {
        switch state {
        case .bluetoothOff: "bluetoothOff"
        case .unauthorized: "unauthorized"
        case .unavailable: "unavailable"
        case .searching: "searching"
        case .choosing(let rowers): "choosing (\(rowers.count))"
        case .connecting(let name): "connecting \(name)"
        case .connected(let name): "connected \(name)"
        case .reconnecting(let name): "reconnecting \(name)"
        case .unsupported(let machine): "unsupported \(machine) (type \(String(format: "%02X", machine.typeCode)))"
        }
    }

    private var exportText: String {
        let bundle = Bundle.main.infoDictionary
        let version = "\(bundle?["CFBundleShortVersionString"] ?? "?") (\(bundle?["CFBundleVersion"] ?? "?"))"
        var lines = [
            "Rower debug export \(Date().formatted(.iso8601))",
            "App: \(version), \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "State: \(describe(device.connection))",
            "Demo: \(isDemo ? "yes" : "no")",
            "Device info: \(infoText)",
            "Desired: \(device.desired.runState), level \(device.desired.level)",
            "Last command: \(device.lastCommand.map { hex($0) } ?? "-")",
        ]
        if let r = device.reading {
            lines.append("Reading at \(milliseconds(r.receivedAt)): spm \(text(r.strokeRate)), strokes \(text(r.strokeCount)), "
                + "distance \(text(r.distanceMeters)) m, kcal \(text(r.calories)), rower HR \(text(r.gripHeartRate)), "
                + "console state \(r.consoleRunState.map { "\($0)" } ?? "-"), console level \(text(r.consoleLevel)), "
                + "level changed \(r.levelChangedAtConsole ? "yes" : "no")")
            lines.append("Totals: strokes \(r.totals.strokes), distance \(r.totals.distanceMeters) m, kcal \(r.totals.calories)")
        } else {
            lines.append("Reading: -")
        }
        lines.append("Frame log (newest first, time since device start; < received, > sent):")
        for entry in device.frameLog {
            lines.append("\(milliseconds(entry.at)) \(entry.direction == .sent ? ">" : "<") \(entry.hex)  \(entry.summary)")
        }
        return lines.joined(separator: "\n")
    }

    private func milliseconds(_ duration: Duration) -> String {
        let ms = duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
        return String(format: "%lld.%03lld s", ms / 1000, ms % 1000)
    }
}

/// Entry point used by `RootView`: wires the active device and the demo triggers.
struct RowerDebugScreen: View {
    @Environment(DeviceManager.self) private var deviceManager

    var body: some View {
        RowerDebugView(device: deviceManager.device.state, isDemo: deviceManager.isDemo,
                       onTrigger: { deviceManager.trigger($0) },
                       onSetDesired: { deviceManager.setDesired($0) },
                       onResetTotals: { deviceManager.resetTotals() })
    }
}

#Preview("Rower debug: motorised") {
    NavigationStack { RowerDebugView(device: PreviewRower.motorised, isDemo: false) }
}

#Preview("Rower debug: manual") {
    NavigationStack { RowerDebugView(device: PreviewRower.manual, isDemo: true) }
}

#Preview("Rower debug: after counter reset") {
    NavigationStack { RowerDebugView(device: PreviewRower.afterCounterReset, isDemo: false) }
}

#Preview("Rower debug: no data") {
    NavigationStack { RowerDebugView(device: PreviewRower.noData, isDemo: false) }
}
#endif
