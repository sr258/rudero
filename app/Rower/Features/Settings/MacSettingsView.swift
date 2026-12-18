import OSLog
import RowerKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// One tab of the Mac settings window (S11b Decision 11, UC-32 AC4): the sections of the iOS
/// pages in one grouped `Form`. Cross-platform, so the iOS gallery renders every tab.
struct MacSettingsTabContent: View {
    let tab: MacSettingsTab
    let pages: SettingsPageBuilder
    @State private var editingGoal = false

    var body: some View {
        switch tab {
        case .training:
            Form {
                Section {
                    LabeledContent("Weekly goal") {
                        HStack {
                            Text(verbatim: SettingsSummary.weeklyGoal(pages.weeklyGoal))
                            Button("Change…") { editingGoal = true }
                                .accessibilityIdentifier("settings.mac.changeGoal")
                        }
                    }
                }
                pages.sections(.workout, header: "Workout")
                pages.sections(.sounds, header: "Sounds & Voice")
                pages.sections(.metrics)
            }
            .formStyle(.grouped)
            .sheet(isPresented: $editingGoal) {
                WeeklyGoalSheet()
                    #if os(macOS)
                    .frame(minWidth: 420, minHeight: 420)
                    #endif
            }
        case .display:
            form {
                DisplaySettingsSections(appearance: pages.appearance, onSetAppearance: pages.onSetAppearance)
            }
        case .profile:
            form { pages.sections(.profile) }
        case .devices:
            // Scans only while the tab is selected (UC-03 AC1): `MacSettingsView` follows the
            // selected tab, not this view's appear/disappear.
            form {
                pages.sections(.rower, header: "Rower")
                pages.sections(.strap, header: "Heart rate strap")
            }
        case .iCloud:
            form { pages.sections(.iCloud) }
        case .data:
            form { pages.sections(.data) }
        case .about:
            form {
                AboutSettingsSections(version: pages.version, showsPrivacy: true)
                #if DEBUG
                if let openDeveloper = pages.openDeveloper {
                    DeveloperSettingsSection(openDeveloper: openDeveloper)
                }
                #endif
            }
        case .support:
            SupportScreen()
        }
    }

    private func form(@ViewBuilder _ sections: () -> some View) -> some View {
        Form { sections() }.formStyle(.grouped)
    }
}

#if os(macOS)
/// The Mac settings window (⌘,, S11b Decisions 11–13): tabs over `SettingsPages`, the same
/// state and closures as the iOS sheet.
struct MacSettingsView: View {
    @Environment(SettingsNavigation.self) private var navigation
    @Environment(DeviceManager.self) private var deviceManager
    @State private var window = SettingsWindowHandle()
    private static let log = Logger(subsystem: "de.rettig.rower", category: "Settings")

    var body: some View {
        container
            .frame(width: 520)
            .frame(minHeight: 420, idealHeight: 620)
            .background(SettingsWindowReader(handle: window))
            .onAppear {
                // Closing the window may not remove this view (Decision 12): the window's own
                // close notification resets as well.
                window.onClose = { closed("willClose") }
            }
            .onDisappear { closed("onDisappear") }
            // The strap scan follows the selected tab (UC-03 AC1); TabView appear/disappear on a tab
            // switch is not reliable on macOS.
            .onChange(of: navigation.macTab, initial: true) { old, tab in
                if tab == .devices {
                    deviceManager.startStrapScan()
                } else if old == .devices {
                    deviceManager.stopStrapScan()
                }
            }
    }

    @ViewBuilder private var container: some View {
        #if DEBUG
        SettingsPages(openDeveloper: { route in
            navigation.developerRequest = route
            window.close()
        }, afterDelete: { window.close() }) { tabs($0) }
        #else
        SettingsPages(afterDelete: { window.close() }) { tabs($0) }
        #endif
    }

    private func tabs(_ pages: SettingsPageBuilder) -> some View {
        @Bindable var navigation = navigation
        return TabView(selection: $navigation.macTab) {
            ForEach(MacSettingsTab.allCases, id: \.self) { tab in
                tabContent(tab, pages: pages)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        // The window cannot be closed while a wipe runs, so its failure alert cannot be lost (UC-24 AC1).
        .onChange(of: pages.deletingAllData != nil) { _, deleting in window.setClosable(!deleting) }
    }

    /// Profile, iCloud, Health footers and About link to the privacy policy: they need a stack to push it.
    @ViewBuilder private func tabContent(_ tab: MacSettingsTab, pages: SettingsPageBuilder) -> some View {
        switch tab {
        case .profile, .iCloud, .about:
            NavigationStack { MacSettingsTabContent(tab: tab, pages: pages) }
        default:
            MacSettingsTabContent(tab: tab, pages: pages)
        }
    }

    /// The window closed: no strap scan left running, and the next opening starts on Training.
    private func closed(_ source: StaticString) {
        Self.log.info("settings window closed (\(source, privacy: .public))")
        if navigation.macTab == .devices { deviceManager.stopStrapScan() }
        navigation.reset()
    }
}

/// The settings window, captured when the view moves into it (weak; never read from `NSApp`
/// after the wipe, plan review S5). Reports its close and keeps it in front with "Keep Window
/// on Top" (UC-26 AC5, plan review S6).
@MainActor final class SettingsWindowHandle {
    private(set) weak var window: NSWindow?
    var onClose: () -> Void = {}
    private var observers: [NSObjectProtocol] = []

    func attach(_ window: NSWindow?) {
        guard window !== self.window else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        self.window = window
        guard let window else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onClose() }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // Both windows float with "Keep Window on Top": the settings window stays in front.
                WindowLevel.applyToAll()
                self?.window?.orderFront(nil)
            }
        })
    }

    func close() { window?.close() }

    /// Removes the close button (and ⌘W) while a wipe runs; `close()` still works.
    func setClosable(_ closable: Bool) {
        guard let window else { return }
        if closable { window.styleMask.insert(.closable) } else { window.styleMask.remove(.closable) }
    }
}

private struct SettingsWindowReader: NSViewRepresentable {
    let handle: SettingsWindowHandle

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.handle = handle
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {}

    final class ReaderView: NSView {
        var handle: SettingsWindowHandle?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            handle?.attach(window)
        }
    }
}
#endif

#if DEBUG
#Preview("Mac settings: Training") {
    NavigationStack { MacSettingsTabContent(tab: .training, pages: .filledFixture) }
        .frame(width: 520, height: 620)
}

#Preview("Mac settings: Profile") {
    NavigationStack { MacSettingsTabContent(tab: .profile, pages: .filledFixture) }
        .frame(width: 520, height: 620)
}

#Preview("Mac settings: Devices") {
    NavigationStack { MacSettingsTabContent(tab: .devices, pages: .macDevicesFixture) }
        .frame(width: 520, height: 620)
}

#Preview("Mac settings: iCloud") {
    NavigationStack { MacSettingsTabContent(tab: .iCloud, pages: .filledFixture) }
        .frame(width: 520, height: 620)
}

#Preview("Mac settings: Data") {
    NavigationStack { MacSettingsTabContent(tab: .data, pages: SettingsPageBuilder()) }
        .frame(width: 520, height: 620)
}

#Preview("Mac settings: About") {
    NavigationStack { MacSettingsTabContent(tab: .about, pages: SettingsPageBuilder()) }
        .frame(width: 520, height: 620)
}

#Preview("Mac settings: Support") {
    NavigationStack { SupportView(products: FakeTipProducts.three) }
        .frame(width: 520, height: 620)
}

extension SettingsPageBuilder {
    /// Mac Devices tab fixture: rower connected, strap connected at 132 bpm, straps nearby.
    static var macDevicesFixture: SettingsPageBuilder {
        var pages = filledFixture
        pages.rowerConnection = .connected(name: Fixtures.deviceName)
        pages.strapDiscovered = Fixtures.discoveredStraps
        pages.strapSelectedID = Fixtures.discoveredStraps[0].id
        return pages
    }
}
#endif
