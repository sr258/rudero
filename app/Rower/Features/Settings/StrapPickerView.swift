import RowerKit
import SwiftUI

/// The Heart rate strap page as sections (S11b Decision 10): the remembered strap with its status
/// and "Forget Strap", then the nearby sensors (or why there are none).
struct StrapSettingsSections: View {
    var name: String? = nil
    var state: StrapState = .none
    var heartRate: Int? = nil
    var discovered: [DiscoveredStrap] = []
    var selectedID: UUID? = nil
    var onSelect: (DiscoveredStrap) -> Void = { _ in }
    var onForget: () -> Void = {}
    var onOpenSettings: @MainActor () -> Void = openSystemSettings
    /// Header of the first section in the Mac Devices tab (the remembered strap, else the nearby
    /// list); the iOS page has none.
    var header: LocalizedStringKey? = nil

    var body: some View {
        if let name {
            if let header {
                Section { remembered(name) } header: { Text(header) }
            } else {
                Section { remembered(name) }
            }
        }
        Section {
            nearby
        } header: {
            HStack(spacing: 8) {
                if let header, name == nil {
                    Text(header)
                } else {
                    Text("Nearby sensors")
                }
                // Spins only while a scan can run (not with Bluetooth off, denied or missing).
                if isScanning {
                    ProgressView().controlSize(.small)
                }
            }
        } footer: {
            Text("Put on the strap and moisten the electrodes.")
        }
    }

    @ViewBuilder private func remembered(_ name: String) -> some View {
        LabeledContent {
            status
        } label: {
            Text(verbatim: name)
        }
        Button("Forget Strap", action: onForget)
    }

    private var isScanning: Bool {
        switch state {
        case .none, .connecting, .connected: true
        case .bluetoothOff, .unauthorized, .unavailable: false
        }
    }

    /// State of the remembered strap (UC-03 AC3).
    @ViewBuilder private var status: some View {
        switch state {
        case .connected:
            if let heartRate {
                Text("Connected · \(heartRate) bpm")
            } else {
                Text("Connected")
            }
        case .connecting, .none:
            Text("Connecting…")
        case .bluetoothOff:
            Text("Bluetooth is off")
        case .unauthorized:
            Text("Bluetooth access not allowed")
        case .unavailable:
            Text("Bluetooth not available")
        }
    }

    @ViewBuilder private var nearby: some View {
        switch state {
        case .bluetoothOff:
            #if os(iOS)
            Text("Turn on Bluetooth in Control Center or Settings.")
            #else
            Text("Turn on Bluetooth in System Settings.")
            #endif
        case .unauthorized:
            Text("Rudero needs Bluetooth to find your rowing machine. Allow it in the system settings.")
            Button("Open Settings", action: onOpenSettings)
        case .unavailable:
            Text("Bluetooth not available")
        case .none, .connecting, .connected:
            if discovered.isEmpty {
                Text("Searching for heart rate sensors…")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(discovered) { strap in
                    Button {
                        onSelect(strap)
                    } label: {
                        HStack {
                            Text(verbatim: strap.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            SignalStrengthLabel(strength: strap.signal)
                            if strap.id == selectedID {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                                    .accessibilityLabel(Text("Selected"))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("strap.\(strap.id.uuidString)")
                }
            }
        }
    }
}

/// Signal strength as text plus bars (same wording as the rower list); "Connected" for a strap
/// already connected to the system, which has no signal value.
private struct SignalStrengthLabel: View {
    let strength: SignalStrength?

    var body: some View {
        HStack(spacing: 6) {
            switch strength {
            case nil:
                Text("Connected")
            case .strong:
                Text("Strong signal")
                Image(systemName: "cellularbars", variableValue: 1).accessibilityHidden(true)
            case .medium:
                Text("Medium signal")
                Image(systemName: "cellularbars", variableValue: 0.6).accessibilityHidden(true)
            case .weak:
                Text("Weak signal")
                Image(systemName: "cellularbars", variableValue: 0.3).accessibilityHidden(true)
            }
        }
        .foregroundStyle(.secondary)
    }
}

#if DEBUG
#Preview("Strap page: searching") {
    NavigationStack { SettingsPageBuilder().page(.strap) }
}

#Preview("Strap page: list") {
    NavigationStack {
        SettingsPageBuilder(strapName: Fixtures.strapName, strapState: .connected, strapHeartRate: 132,
                            strapDiscovered: Fixtures.discoveredStraps,
                            strapSelectedID: Fixtures.discoveredStraps[0].id).page(.strap)
    }
}

#Preview("Strap page: Bluetooth off") {
    NavigationStack { SettingsPageBuilder(strapState: .bluetoothOff).page(.strap) }
}

#Preview("Strap page: Bluetooth not allowed") {
    NavigationStack { SettingsPageBuilder(strapState: .unauthorized).page(.strap) }
}

#Preview("Strap page: connected") {
    NavigationStack {
        SettingsPageBuilder(strapName: Fixtures.strapName, strapState: .connected, strapHeartRate: 132).page(.strap)
    }
}

#Preview("Strap page: connecting") {
    NavigationStack { SettingsPageBuilder(strapName: Fixtures.strapName, strapState: .connecting).page(.strap) }
}
#endif
