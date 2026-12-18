import Foundation
import RowerKit
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The *Device not supported* texts and the tester mail link (UC-01 AC4, S11 Decisions 7/8).
enum SupportMail {
    /// Info.plist key filled from the `CONTACT_EMAIL` build setting (git-ignored `Local.xcconfig`).
    static let infoKey = "RowerContactEmail"

    /// The configured contact address, `nil` when the build setting is empty.
    static var configuredAddress: String? {
        address(from: Bundle.main.object(forInfoDictionaryKey: infoKey) as? String)
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// A trimmed, non-empty address or `nil`.
    static func address(from raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// A new mail to `address` with the machine in the subject and its type code and the app
    /// version in the body; `nil` without an address (the link is hidden then). Subject and body
    /// stay English: they are read by the developer, not shown in the app.
    static func url(address: String?, machine: CardiofitMachine, appVersion: String) -> URL? {
        guard let address = Self.address(from: address) else { return nil }
        let subject = englishName(machine).map { "Rudero: help test \($0) support" } ?? "Rudero: device support"
        let code = String(machine.typeCode, radix: 16, uppercase: true)
        let body = "Device type code: 0x\(code.count < 2 ? "0" + code : code)\nApp version: \(appVersion)"
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        return components.url
    }

    /// The machine name used in the mail subject; `nil` for rowers and unknown codes.
    static func englishName(_ machine: CardiofitMachine) -> String? {
        switch machine {
        case .treadmill: "treadmill"
        case .bike: "bike"
        case .elliptical: "elliptical"
        case .stepper: "stepper"
        case .manualBike: "manual bike"
        case .manualElliptical: "manual elliptical"
        case .rower, .manualRower, .unknown: nil
        }
    }

    /// The lower-case machine name shown in the Home texts; `nil` for rowers and unknown codes.
    /// Each name is its own catalog key, so a translation can inflect it.
    static func localizedName(_ machine: CardiofitMachine) -> String? {
        switch machine {
        case .treadmill: String(localized: "treadmill", comment: "Cardiofit machine name in 'This console is a %@.'")
        case .bike: String(localized: "bike", comment: "Cardiofit machine name in 'This console is a %@.'")
        case .elliptical: String(localized: "elliptical", comment: "Cardiofit machine name in 'This console is a %@.'")
        case .stepper: String(localized: "stepper", comment: "Cardiofit machine name in 'This console is a %@.'")
        case .manualBike: String(localized: "manual bike", comment: "Cardiofit machine name in 'This console is a %@.'")
        case .manualElliptical:
            String(localized: "manual elliptical", comment: "Cardiofit machine name in 'This console is a %@.'")
        case .rower, .manualRower, .unknown: nil
        }
    }

    /// The explanation below "Device not supported".
    static func message(for machine: CardiofitMachine) -> String {
        if let name = localizedName(machine) {
            return String(localized: "This console is a \(name). Rudero supports Cardiofit rowing machines only.",
                          comment: "Home, device not supported; %@ is the machine name, e.g. bike")
        }
        return String(localized: "This console is not a rowing machine. Rudero supports Cardiofit rowing machines only.",
                      comment: "Home, device not supported, unknown machine type")
    }

    /// Title of the mail link. The compact status line (short screens, buttons beside "Try demo
    /// mode") always uses the short "Get in touch": "Help test manual elliptical support" would be
    /// truncated there or push the start buttons below the screen (iPhone SE with the goal card).
    static func linkTitle(for machine: CardiofitMachine, compact: Bool = false) -> String {
        if !compact, let name = localizedName(machine) {
            return String(localized: "Help test \(name) support",
                          comment: "Home, device not supported: link that writes a mail; %@ is the machine name")
        }
        return String(localized: "Get in touch", comment: "Home, device not supported, unknown machine: mail link")
    }
}

/// The mail link of *Device not supported*. When no mail app accepts the link, an alert shows
/// the address with "Copy address" (S11 Decision 8).
struct SupportMailLink: View {
    let machine: CardiofitMachine
    let address: String
    let url: URL
    /// In the compact status line: a bordered button at the demo button's size (NFR-22).
    var compact = false
    @State private var showsNoMailAlert: Bool
    @Environment(\.openURL) private var openURL

    init(machine: CardiofitMachine, address: String, url: URL, compact: Bool = false, showsNoMailAlert: Bool = false) {
        self.machine = machine
        self.address = address
        self.url = url
        self.compact = compact
        _showsNoMailAlert = State(initialValue: showsNoMailAlert)
    }

    var body: some View {
        Group {
            if compact {
                Button(action: open) {
                    Text(SupportMail.linkTitle(for: machine, compact: true)).lineLimit(1).frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
            } else {
                Button(SupportMail.linkTitle(for: machine), action: open)
            }
        }
        .accessibilityIdentifier("home.supportMail")
        .alert("No mail app is set up", isPresented: $showsNoMailAlert) {
            Button("Copy address", action: copyAddress)
            Button("OK", role: .cancel) {}
        } message: {
            Text("Write to \(address).")
        }
    }

    private func open() {
        openURL(url) { accepted in
            if !accepted { showsNoMailAlert = true }
        }
    }

    private func copyAddress() {
        #if os(iOS)
        UIPasteboard.general.string = address
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
        #endif
    }
}

#if DEBUG
#Preview("Support mail: no mail app alert") {
    SupportMailLink(machine: .bike, address: Fixtures.contactAddress,
                    url: SupportMail.url(address: Fixtures.contactAddress, machine: .bike, appVersion: "0.1.0")!,
                    showsNoMailAlert: true)
}
#endif
