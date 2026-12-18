import RowerKit
import SwiftUI

/// Connection status of the remembered rower on the Rower page (UC-03 AC3).
enum RowerStatus: Equatable {
    case connected, connecting, notConnected
}

enum RowerPageRules {
    /// `.connected` / `.connecting` only for the remembered rower itself; any other state or
    /// another console's name reads "Not connected".
    static func status(connection: ConnectionState, rememberedName: String) -> RowerStatus {
        switch connection {
        case .connected(let name) where name == rememberedName: .connected
        case .connecting(let name) where name == rememberedName: .connecting
        case .reconnecting(let name) where name == rememberedName: .connecting
        default: .notConnected
        }
    }
}

/// The Rower page (S11b Decision 9): the remembered rower with its status and "Forget Rower",
/// and the demo mode switches (UC-04 AC6).
struct RowerSettingsSections: View {
    var rememberedName: String? = nil
    var status: RowerStatus = .notConnected
    var isDemo = false
    var onForget: () -> Void = {}
    var onSetDemo: (Bool) -> Void = { _ in }
    var showDemoOnHome = true
    var onSetShowDemoOnHome: (Bool) -> Void = { _ in }
    /// Header of the first section in the Mac Devices tab; the iOS page has none.
    var header: LocalizedStringKey? = nil

    var body: some View {
        if let header {
            Section { remembered } header: { Text(header) }
        } else {
            Section { remembered }
        }
        Section {
            Toggle("Demo mode", isOn: Binding(get: { isDemo }, set: { onSetDemo($0) }))
            Toggle("Show on Home", isOn: Binding(get: { showDemoOnHome }, set: { onSetShowDemoOnHome($0) }))
        } header: {
            Text("Demo")
        } footer: {
            Text("When off, Home no longer offers demo mode. You can still switch it on here.")
        }
    }

    @ViewBuilder private var remembered: some View {
        if let rememberedName {
            LabeledContent {
                switch status {
                case .connected: Text("Connected")
                case .connecting: Text("Connecting…")
                case .notConnected: Text("Not connected")
                }
            } label: {
                Text(verbatim: rememberedName)
            }
            Button("Forget Rower", action: onForget)
        } else {
            Text("No rower remembered")
        }
    }
}
