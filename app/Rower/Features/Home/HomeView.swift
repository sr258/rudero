import RowerKit
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Everything the home screen shows, as a plain value so previews and the gallery need no device.
@MainActor struct HomeModel {
    var connection: ConnectionState
    var kind: RowerKind = .motorised
    var levelRange: ClosedRange<Int> = 1...24
    var deviceInfoReceived = true
    var isDemo = false
    /// Settings "Show on Home" on the Rower page (UC-04 AC6); off hides the demo button and hint unless demo is on.
    var showDemoOnHome = true
    /// "Later" in onboarding: Bluetooth is not started yet; the status offers "Allow Bluetooth" (UC-21 AC3).
    var bluetoothDeferred = false
    /// Starts Bluetooth, so the system permission dialog follows this tap.
    var onAllowBluetooth: () -> Void = {}
    /// A session can start: the rower (or the demo rower) is connected (UC-05 AC1).
    var canRow = false
    var onJustRow: () -> Void = {}
    /// Opens the target picker (UC-06).
    var onRowWithTarget: () -> Void = {}
    /// Opens the intervals sheet (UC-10).
    var onIntervals: () -> Void = {}
    /// Opens the programs sheet (UC-11).
    var onPrograms: () -> Void = {}
    var onSelect: (DiscoveredRower) -> Void = { _ in }
    var onStartDemo: () -> Void = {}
    var onEndDemo: () -> Void = {}
    /// Weekly goal below the start buttons (UC-20).
    var weeklyGoal: WeeklyGoalHome = .hidden
    var onOpenWeeklyGoal: () -> Void = {}
    var onHideWeeklyGoal: () -> Void = {}
    var onOpenSettings: @MainActor () -> Void = openSystemSettings
    /// Contact address for the *Device not supported* mail link; `nil` hides the link (UC-01 AC4).
    var supportAddress: String?
    var appVersion = SupportMail.appVersion

    /// Defaults key of the Settings switch "Show on Home" (Rower page); absent means on (the `@AppStorage` default).
    static let showDemoKey = "home.showDemo"

    /// The demo button (Try / End) shows while the switch is on, and always while demo is running so it can be ended.
    static func showsDemoButton(isDemo: Bool, showDemoOnHome: Bool) -> Bool { isDemo || showDemoOnHome }

    /// The "You can try the app in demo mode." sentence only makes sense while Home offers demo mode.
    static func showsDemoHint(showDemoOnHome: Bool) -> Bool { showDemoOnHome }

    /// The deferred line replaces the connection status while Bluetooth waits for the user; demo mode
    /// shows its own status.
    static func showsBluetoothDeferred(bluetoothAllowed: Bool, isDemo: Bool) -> Bool {
        !bluetoothAllowed && !isDemo
    }

    /// The mail link of *Device not supported*; `nil` (link hidden) in other states or without an address.
    static func supportMailURL(connection: ConnectionState, address: String?, appVersion: String) -> URL? {
        guard case .unsupported(let machine) = connection else { return nil }
        return SupportMail.url(address: address, machine: machine, appVersion: appVersion)
    }
}

/// Opens the system's Bluetooth privacy settings.
@MainActor func openSystemSettings() {
    #if os(iOS)
    if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
    }
    #else
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
        NSWorkspace.shared.open(url)
    }
    #endif
}

/// How Home arranges its parts for a width (NFR-21): wide (iPad, Mac, iPhone landscape) puts the
/// start buttons left and the goal card right; narrow stacks the card below the buttons.
struct HomeLayout: Equatable {
    enum Tiles: Equatable {
        /// "Row with a target", "Intervals", "Programs" side by side.
        case row
        /// "Row with a target" full width, "Intervals" and "Programs" side by side below.
        case targetThenPair
        /// One tile per row (accessibility text sizes).
        case column
    }

    var isWide: Bool
    var tiles: Tiles
    /// Short screens (iPhone landscape): buttons at their NFR-22 minimum, smaller icons, the goal
    /// card with ring and text in a row, so the start block fits above the tab bar.
    var isShort = false
    /// Short buttons on a tall screen (`shortened`), not a short screen.
    var isShortened = false
    /// Large start buttons, tiles and goal card (`enlarged`): a big screen (iPad, large Mac window)
    /// gets one block that fills it instead of a small block between empty bands (NFR-21).
    var isLarge = false
    /// I-27: the status buttons ("Allow Bluetooth", "Try demo mode") stand one below the other instead
    /// of side by side. A fixed rule, not a nested `ViewThatFits` (its measuring passes multiplied and
    /// overflowed the 1 MB main-thread stack of a device).
    var stacksStatusButtons = false

    /// Below this content width (a 320 pt screen) two status buttons side by side would be truncated.
    static let statusButtonsMinWidth: CGFloat = 300

    /// From this content width on the layout is wide.
    static let wideMinWidth: CGFloat = 640
    /// Width of the goal card and its gap to the buttons in the wide layout.
    static let cardWidth: CGFloat = 300
    /// Short screens: a narrower card leaves the tiles room for icon and title side by side.
    static let shortCardWidth: CGFloat = 260
    static let cardGap: CGFloat = 24
    /// Widest start-button column; wider only stretches the buttons.
    static let maxColumnWidth: CGFloat = 600
    /// Three tiles need this column width, so titles such as "Programs" never break mid-word.
    static let tileRowMinWidth: CGFloat = 380

    /// Height of the "Row with a target", "Intervals" and "Programs" tiles in every variant (at least;
    /// a wrapping title or large text grows them).
    var tileHeight: CGFloat { isShort ? 63 : isLarge ? 170 : 88 }

    /// Below this content height the layout is short.
    static let shortMaxHeight: CGFloat = 500

    static func make(width: CGFloat, height: CGFloat = .infinity, accessibilityText: Bool) -> HomeLayout {
        let isWide = width >= wideMinWidth
        let column = isWide ? min(width - cardWidth - cardGap, maxColumnWidth) : min(width, 560)
        let tiles: Tiles = accessibilityText ? .column
            : isWide && column >= tileRowMinWidth ? .row : .targetThenPair
        return HomeLayout(isWide: isWide, tiles: tiles, isShort: height < shortMaxHeight,
                          stacksStatusButtons: accessibilityText || width < statusButtonsMinWidth)
    }

    /// Large figures from this content size on (iPad in both orientations, a large Mac window).
    static let largeMinWidth: CGFloat = 760
    static let largeMinHeight: CGFloat = 640
    /// Start-button column and goal card in the large layout.
    static let largeColumnWidth: CGFloat = 760
    static let largeCardWidth: CGFloat = 360

    /// Whether the large layout is tried first (it still falls back when it does not fit).
    static func allowsLarge(width: CGFloat, height: CGFloat, accessibilityText: Bool) -> Bool {
        !accessibilityText && width >= largeMinWidth && height >= largeMinHeight
    }

    /// From this content width the large goal card stands beside the start buttons (iPad landscape);
    /// narrower (iPad portrait) it goes below them, so the three tiles keep their titles whole.
    static let largeWideMinWidth: CGFloat = 1000

    /// The large layout for a content `width`: tiles in a row, the card beside or below.
    func enlarged(width: CGFloat) -> HomeLayout {
        var layout = self
        layout.isLarge = true
        layout.isWide = width >= Self.largeWideMinWidth
        layout.tiles = .row
        return layout
    }

    /// Without a demo button the regular block is centred between the top screen edge and the tab bar
    /// (the view extends under the navigation bar); everything else keeps the area below the bar.
    static func extendsUnderNavigationBar(hasDemoButton: Bool, isChoosing: Bool) -> Bool {
        !hasDemoButton && !isChoosing
    }

    /// The same layout with the short start buttons, for a tall screen whose content does not fit
    /// otherwise (iPhone SE portrait without a rower and with the goal card).
    var shortened: HomeLayout {
        var layout = self
        layout.isShort = true
        layout.isShortened = true
        return layout
    }
}

struct HomeView: View {
    let model: HomeModel
    @Environment(\.dynamicTypeSize) private var typeSize
    /// One icon height for all tiles, so the SF Symbol and the custom symbols line their titles up.
    @ScaledMetric(relativeTo: .title) private var tileIconHeight: CGFloat = 36

    private var isChoosing: Bool {
        if case .choosing = model.connection { return true }
        return false
    }

    var body: some View {
        // The outer reader is the area below the navigation bar, the inner one (when extended) the full
        // height from the screen top: their height difference is the bar inset (`safeAreaInsets` reads 0).
        GeometryReader { safe in
        GeometryReader { geometry in
            let barInset = HomeLayout.extendsUnderNavigationBar(hasDemoButton: hasDemoButton, isChoosing: isChoosing)
                ? max(0, geometry.size.height - safe.size.height) : 0
            let height = geometry.size.height - barInset
            let layout = HomeLayout.make(width: geometry.size.width - 32, height: height,
                                         accessibilityText: typeSize.isAccessibilitySize)
            if isChoosing {
                // The rower list scrolls by itself; the goal card is not shown (S09 Decision 12).
                VStack(spacing: 20) {
                    status
                    rowButtons(layout).frame(maxWidth: 560)
                    actions
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if layout.isShort {
                    // Short screens (iPhone landscape): no scrolling while it fits, so nothing sits
                    // under the tab bar; larger text falls back to scrolling.
                    ViewThatFits(in: .vertical) {
                        stack(layout, compactStatus: true).frame(maxHeight: .infinity).padding(.top, barInset)
                        ScrollView { stack(layout, compactStatus: true) }.padding(.top, barInset)
                    }
                } else {
                    // Nothing under the tab bar and no scrolling in the first state (NFR-21): the first
                    // variant that fits is shown. Full status with the demo button below; else the status
                    // as one compact block with the demo button in it (iPhone portrait without a rower and
                    // with the goal card); else also the short start buttons (iPhone SE); only large text
                    // scrolls.
                    ViewThatFits(in: .vertical) {
                        if HomeLayout.allowsLarge(width: geometry.size.width - 32, height: height,
                                                  accessibilityText: typeSize.isAccessibilitySize) {
                            // Connected (and demo): status and demo button in one line above the block.
                            stack(layout.enlarged(width: geometry.size.width - 32), compactStatus: isConnected).frame(maxHeight: .infinity).padding(.top, barInset)
                        }
                        stack(layout, compactStatus: false, barInset: barInset).frame(maxHeight: .infinity)
                        stack(layout, compactStatus: true, barInset: barInset).frame(maxHeight: .infinity)
                        stack(layout.shortened, compactStatus: true, barInset: barInset).frame(maxHeight: .infinity)
                        ScrollView {
                            stack(layout, compactStatus: false).frame(minHeight: height)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .padding(.top, barInset)
                    }
                }
            }
        }
        .ignoresSafeArea(.container, edges: HomeLayout.extendsUnderNavigationBar(hasDemoButton: hasDemoButton, isChoosing: isChoosing) ? .top : [])
        }
    }

    /// Status, start block and demo button, centred vertically in the space offered.
    private func stack(_ layout: HomeLayout, compactStatus useCompactStatus: Bool, barInset: CGFloat = 0) -> some View {
        VStack(spacing: useCompactStatus ? 0 : 20) {
            // `barInset`: the block never moves above the bottom of the navigation bar (16 pt padding above).
            Spacer(minLength: max(0, barInset - 16))
            if useCompactStatus {
                // Status and demo button in one line at the top, nothing below the start block.
                // No spacing around the spacers: every point counts here.
                VStack(spacing: 20) {
                    compactStatus(stackedButtons: layout.stacksStatusButtons)
                    main(layout)
                }
                Spacer(minLength: 0)
            } else if layout.isLarge {
                // Large screens: the demo button stays with the block, which is centred (NFR-21).
                VStack(spacing: 32) {
                    status
                    main(layout)
                    if hasDemoButton { actions }
                }
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 32) {
                    status
                    main(layout)
                }
                Spacer(minLength: 0)
                // Without a demo button nothing may follow: an empty `actions` still adds its 8 pt
                // padding and a 20 pt gap below the block, so the gaps above and below differ.
                if hasDemoButton { actions }
            }
        }
        .padding(.horizontal)
        // Short: status 44 + 20 + "Just row" 77 + 20 + tiles 77 + 20 to the tab bar = 258 pt.
        .padding(.top, layout.isShort ? 0 : 16)
        // iPhone landscape: 20 pt to the tab bar; portrait keeps 16 pt, so the shortened layout fits
        // the iPhone SE (510 pt with the goal card).
        .padding(.bottom, layout.isShort && !layout.isShortened ? 20 : 16)
        .frame(maxWidth: .infinity)
    }

    /// Start buttons and the goal card: side by side when wide, stacked when narrow.
    @ViewBuilder private func main(_ layout: HomeLayout) -> some View {
        if layout.isWide && model.weeklyGoal != .hidden {
            // The card is as high as the button block: one composition, top and bottom aligned.
            HStack(spacing: layout.isLarge ? 32 : HomeLayout.cardGap) {
                rowButtons(layout).frame(maxWidth: layout.isLarge ? HomeLayout.largeColumnWidth : HomeLayout.maxColumnWidth)
                goal(stacked: !layout.isShort, fillsHeight: true, large: layout.isLarge)
                    .frame(width: layout.isShort ? HomeLayout.shortCardWidth
                           : layout.isLarge ? HomeLayout.largeCardWidth : HomeLayout.cardWidth)
                    .frame(maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 20) {
                rowButtons(layout)
                goal(stacked: false, fillsHeight: false, large: layout.isLarge)
            }
            .frame(maxWidth: layout.isLarge ? HomeLayout.largeColumnWidth : layout.isWide ? HomeLayout.maxColumnWidth : 560)
        }
    }

    private func goal(stacked: Bool, fillsHeight: Bool, large: Bool) -> some View {
        WeeklyGoalHomeView(state: model.weeklyGoal, isStacked: stacked, fillsHeight: fillsHeight, isLarge: large,
                           onOpen: model.onOpenWeeklyGoal, onHide: model.onHideWeeklyGoal)
    }

    /// The connection status as one calm line at the top, with the demo badge. States that need
    /// an explanation (Bluetooth off, searching, choosing …) keep their content.
    @ViewBuilder private var status: some View {
        if model.bluetoothDeferred {
            OneLineOrStacked(spacing: 20, stackedSpacing: 20) { deferredParts(compact: false) }
                .font(.callout)
        } else {
            connectionStatus
        }
    }

    /// "Bluetooth not allowed yet" and the button that starts Bluetooth (UC-21 AC3): calm, one line
    /// like the other states; the system dialog follows the tap.
    @ViewBuilder private func deferredParts(compact: Bool) -> some View {
        deferredLabel
        allowBluetoothButton(compact: compact)
    }

    private var deferredLabel: some View {
        Label("Bluetooth not allowed yet", systemImage: "antenna.radiowaves.left.and.right")
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func allowBluetoothButton(compact: Bool) -> some View {
        // Sized like the demo button next to it: visibly ≥ 44 pt in both layouts.
        Button(action: model.onAllowBluetooth) { demoLabel("Allow Bluetooth", compact: compact) }
            .buttonStyle(.bordered)
            .controlSize(compact ? .regular : .large)
            .accessibilityIdentifier("home.allowBluetooth")
    }

    @ViewBuilder private var connectionStatus: some View {
        switch model.connection {
        case .connected(let name):
            line {
                Text("Connected to \(name)").bold()
                Text(kindDescription).foregroundStyle(.secondary)
            }
        case .connecting(let name):
            line {
                ProgressView()
                Text("Connecting to \(name)…")
            }
        case .reconnecting:
            // Calm, neutral: the rower is simply off; reconnecting continues silently (K18).
            line { Text("Rower off – turn it on to connect").foregroundStyle(.secondary) }
        default:
            VStack(spacing: 16) {
                if model.isDemo { demoBadge }
                content
            }
        }
    }

    /// The status as one line with a small icon and the demo button, for short screens. The
    /// explanations of the full states are left out; the title says what is wrong.
    private func compactStatus(stackedButtons: Bool) -> some View {
        // One line where it fits (landscape); on narrow screens (portrait) the buttons go in a row below
        // the status, 20 pt apart (NFR-22).
        OneLineOrStacked(spacing: 20, stackedSpacing: 8) {
            compactStatusLabel
            // I-27: stacked when side by side would truncate the labels (320 pt).
            if stackedButtons {
                VStack(spacing: 8) { compactStatusButtons }
            } else {
                HStack(spacing: 20) { compactStatusButtons }
            }
        }
    }

    @ViewBuilder private var compactStatusLabel: some View {
        if model.bluetoothDeferred {
            deferredLabel.font(.callout)
        } else {
            // Never truncated (NFR-21): one line; else the badge and the status stacked.
            OneLineOrStacked(spacing: 10, stackedSpacing: 4) {
                if model.isDemo { demoBadge }
                compactStatusText
            }
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .font(.callout)
        }
    }

    @ViewBuilder private var compactStatusButtons: some View {
        if model.bluetoothDeferred {
            allowBluetoothButton(compact: true).font(.callout)
        } else if case .unauthorized = model.connection {
            // Sized like the demo button next to it (≥ 44 pt, NFR-22).
            Button(action: model.onOpenSettings) { demoLabel("Open Settings", compact: true) }
                .buttonStyle(.bordered)
        } else if case .unsupported(let machine) = model.connection {
            supportMailLink(machine, compact: true)
        }
        demoButton(compact: true)
    }

    @ViewBuilder private var compactStatusText: some View {
        switch model.connection {
        case .connected(let name):
            Text("Connected to \(name)").bold().layoutPriority(1)
            Text(kindDescription).foregroundStyle(.secondary)
        case .connecting(let name):
            ProgressView()
            Text("Connecting to \(name)…")
        case .reconnecting:
            Text("Rower off – turn it on to connect").foregroundStyle(.secondary)
        case .bluetoothOff:
            Label("Bluetooth is off", systemImage: "antenna.radiowaves.left.and.right.slash").bold()
        case .unauthorized:
            Label("Bluetooth access not allowed", systemImage: "lock.shield").bold()
        case .unavailable:
            Label("Bluetooth not available", systemImage: "antenna.radiowaves.left.and.right.slash").bold()
        case .searching:
            ProgressView()
            Text("Searching for your rower…").bold()
        case .unsupported:
            Label("Device not supported", systemImage: "exclamationmark.triangle").bold()
        case .choosing:
            // Choosing has its own layout with the list.
            EmptyView()
        }
    }

    /// One line when it fits, else the parts stacked and centred.
    private func line<Content: View>(@ViewBuilder _ parts: () -> Content) -> some View {
        OneLineOrStacked(spacing: 10, stackedSpacing: 4) {
            if model.isDemo { demoBadge }
            parts()
        }
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .font(.callout)
    }

    private var demoBadge: some View {
        Text("Demo mode")
            .font(.subheadline).bold()
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(.tint.opacity(0.2), in: Capsule())
    }

    @ViewBuilder private var content: some View {
        switch model.connection {
        case .bluetoothOff:
            ContentUnavailableView {
                Label("Bluetooth is off", systemImage: "antenna.radiowaves.left.and.right.slash")
            } description: {
                #if os(iOS)
                Text("Turn on Bluetooth in Control Center or Settings.")
                #else
                Text("Turn on Bluetooth in System Settings.")
                #endif
            }
            .fixedSize(horizontal: false, vertical: true)
        case .unauthorized:
            ContentUnavailableView {
                Label("Bluetooth access not allowed", systemImage: "lock.shield")
            } description: {
                Text("Rudero needs Bluetooth to find your rowing machine. Allow it in the system settings.")
            } actions: {
                Button("Open Settings", action: model.onOpenSettings)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .unavailable:
            ContentUnavailableView {
                Label("Bluetooth not available", systemImage: "antenna.radiowaves.left.and.right.slash")
            } description: {
                if HomeModel.showsDemoHint(showDemoOnHome: model.showDemoOnHome) {
                    Text("You can try the app in demo mode.")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .searching:
            VStack(spacing: 12) {
                ProgressView()
                Text("Searching for your rower…").font(.headline)
                Text("Switch on the rower. If its console has a Bluetooth button, press it.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        case .choosing(let rowers):
            VStack(spacing: 8) {
                Text("Choose your rower").font(.headline)
                List(rowers) { rower in
                    Button { model.onSelect(rower) } label: {
                        HStack {
                            Text(verbatim: rower.name).lineLimit(1)
                            Spacer()
                            signal(rower.signal)
                        }
                    }
                }
            }
        case .unsupported(let machine):
            // The layout of *not authorised* (S11 Decision 7).
            ContentUnavailableView {
                Label("Device not supported", systemImage: "exclamationmark.triangle")
            } description: {
                Text(SupportMail.message(for: machine))
            } actions: {
                supportMailLink(machine, compact: false)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .connecting, .connected, .reconnecting:
            // Shown as one line in `status`.
            EmptyView()
        }
    }

    /// The tester mail link; nothing without a contact address.
    @ViewBuilder private func supportMailLink(_ machine: CardiofitMachine, compact: Bool) -> some View {
        if let address = SupportMail.address(from: model.supportAddress),
           let url = HomeModel.supportMailURL(connection: model.connection, address: address,
                                               appVersion: model.appVersion) {
            SupportMailLink(machine: machine, address: address, url: url, compact: compact)
        }
    }

    /// Start buttons (UC-05 AC1), disabled until a rower is connected: "Just row" as the one
    /// prominent main action, the other starts as tiles (NFR-22: ≥ 88 pt, 20 pt apart).
    private func rowButtons(_ layout: HomeLayout) -> some View {
        VStack(spacing: 20) {
            Button(action: model.onJustRow) {
                HStack(spacing: 12) {
                    Image(systemName: "figure.rower").accessibilityHidden(true)
                    Text("Just row")
                }
                .font(layout.isLarge ? .largeTitle.bold() : .title.bold())
                .frame(maxWidth: .infinity, minHeight: labelHeight(layout))
            }
            .buttonStyle(.borderedProminent)
            tiles(layout)
            if programsDisabledByKind {
                Text("Resistance programs need a rower with adjustable resistance.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .controlSize(.large)
        .disabled(!model.canRow)
    }

    @ViewBuilder private func tiles(_ layout: HomeLayout) -> some View {
        // Tiles inside a fixed-size row stretch to its height; a tile on its own keeps `tileHeight`.
        let inRow = layout.tiles == .row
        let target = tile("Row with a target", image: Image(systemName: "target"), layout: layout,
                          stretches: inRow, action: model.onRowWithTarget)
        let intervals = tile("Intervals", image: Image("intervals"), layout: layout, stretches: layout.tiles != .column,
                             action: model.onIntervals)
            .accessibilityIdentifier("home.intervals")
        let programs = tile("Programs", image: Image("programs"), layout: layout, stretches: layout.tiles != .column,
                            action: model.onPrograms)
            .disabled(programsDisabledByKind)
            .accessibilityIdentifier("home.programs")
        switch layout.tiles {
        case .row:
            // Equal heights, even when one title takes two lines.
            HStack(spacing: 20) { target; intervals; programs }.fixedSize(horizontal: false, vertical: true)
        case .targetThenPair:
            VStack(spacing: 20) {
                target
                HStack(spacing: 20) { intervals; programs }.fixedSize(horizontal: false, vertical: true)
            }
        case .column:
            VStack(spacing: 20) { target; intervals; programs }
        }
    }

    /// Icon above the title; the custom symbols scale with Dynamic Type and take the tint. Short
    /// screens put the icon beside the title, so the tile stays at 77 pt with a two-line title.
    private func tile(_ title: LocalizedStringKey, image: Image, layout: HomeLayout,
                      stretches: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if layout.isShort {
                    HStack(spacing: 8) {
                        image.font(.title3).frame(width: 26).accessibilityHidden(true)
                        // A slightly smaller title, so single words such as "Programs" never break.
                        Text(title).font(.subheadline.weight(.semibold))
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                } else if layout.isLarge {
                    VStack(spacing: 14) {
                        image.font(.largeTitle).frame(height: tileIconHeight * 1.6).accessibilityHidden(true)
                        Text(title).font(.title2.bold()).multilineTextAlignment(.center)
                    }
                } else {
                    VStack(spacing: 8) {
                        image.font(.title).frame(height: tileIconHeight).accessibilityHidden(true)
                        Text(title).font(.headline).multilineTextAlignment(.center)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: layout.tileHeight, maxHeight: stretches ? .infinity : nil)
        }
        .buttonStyle(.bordered)
        // Short screens: the regular size adds about 14 pt, so the tile is still ≥ 77 pt (NFR-22).
        .controlSize(layout.isShort ? .regular : .large)
    }

    /// Label height of "Just row". The large bordered style adds about 30 pt, so short screens get
    /// the NFR-22 main-action minimum of 77 pt, others about 118 pt.
    private func labelHeight(_ layout: HomeLayout) -> CGFloat { layout.isShort ? 47 : layout.isLarge ? 150 : 88 }

    /// Programs change the resistance, so they need a motorised rower (UC-01 AC5).
    private var programsDisabledByKind: Bool { model.kind == .manual }

    /// Demo on/off, apart from the start buttons (≥ 24 pt, NFR-22).
    private var actions: some View {
        demoButton(compact: false).padding(.top, 8)
    }

    /// "End demo" / "Try demo mode"; compact (in the status line) at 44 pt with the regular size.
    @ViewBuilder private func demoButton(compact: Bool) -> some View {
        Group {
            if !HomeModel.showsDemoButton(isDemo: model.isDemo, showDemoOnHome: model.showDemoOnHome) {
                EmptyView()
            } else if model.isDemo {
                Button(action: model.onEndDemo) { demoLabel("End demo", compact: compact) }
            } else if !isConnected {
                Button(action: model.onStartDemo) { demoLabel("Try demo mode", compact: compact) }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(compact ? .regular : .large)
    }

    /// The regular bordered style adds about 14 pt, so 30 pt make the 44 pt minimum (NFR-22).
    private func demoLabel(_ title: LocalizedStringKey, compact: Bool) -> some View {
        Text(title).lineLimit(1).frame(minHeight: compact ? 30 : nil)
    }

    /// Whether `demoButton` shows anything (the stack leaves `actions` out otherwise).
    private var hasDemoButton: Bool {
        HomeModel.showsDemoButton(isDemo: model.isDemo, showDemoOnHome: model.showDemoOnHome)
            && (model.isDemo || !isConnected)
    }

    private var isConnected: Bool {
        switch model.connection {
        case .connected, .reconnecting: true
        default: false
        }
    }

    private var kindDescription: LocalizedStringKey {
        let low = model.levelRange.lowerBound, high = model.levelRange.upperBound
        if !model.deviceInfoReceived { return "Levels \(low)–\(high) (assumed)" }
        switch model.kind {
        case .motorised: return "Rower (levels \(low)–\(high))"
        case .manual: return "Manual rower"
        }
    }

    @ViewBuilder private func signal(_ strength: SignalStrength) -> some View {
        HStack(spacing: 6) {
            switch strength {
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
#Preview("Home: Bluetooth off") { HomeView(model: Fixtures.home(.bluetoothOff)) }
#Preview("Home: not authorised") { HomeView(model: Fixtures.home(.unauthorized)) }
#Preview("Home: Bluetooth deferred") { HomeView(model: Fixtures.home(.searching, bluetoothDeferred: true)) }
#Preview("Home: searching with weekly goal") {
    HomeView(model: Fixtures.home(.searching, weeklyGoal: Fixtures.goalProgress))
}
#Preview("Home: searching with weekly goal, iPhone SE") {
    HomeView(model: Fixtures.home(.searching, weeklyGoal: Fixtures.goalProgress)).frame(width: 375, height: 510)
}
#Preview("Home: unavailable") { HomeView(model: Fixtures.home(.unavailable)) }
#Preview("Home: device not supported (bike)") {
    HomeView(model: Fixtures.home(.unsupported(.bike), supportAddress: Fixtures.contactAddress))
}
#Preview("Home: device not supported (unknown)") {
    HomeView(model: Fixtures.home(.unsupported(.unknown(0x99)), supportAddress: Fixtures.contactAddress))
}
#Preview("Home: device not supported, no contact address") {
    HomeView(model: Fixtures.home(.unsupported(.bike)))
}
#Preview("Home: device not supported, iPhone SE") {
    HomeView(model: Fixtures.home(.unsupported(.manualElliptical), weeklyGoal: .setButton,
                                  supportAddress: Fixtures.contactAddress))
        .frame(maxWidth: 375, maxHeight: 510)
}
#Preview("Home: searching") { HomeView(model: Fixtures.home(.searching)) }
#Preview("Home: choosing") { HomeView(model: Fixtures.home(.choosing(Fixtures.discoveredRowers))) }
#Preview("Home: connecting") { HomeView(model: Fixtures.home(.connecting(name: Fixtures.deviceName))) }
#Preview("Home: connected motorised") { HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName))) }
#Preview("Home: connected manual") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), kind: .manual))
}
#Preview("Home: device info missing") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), deviceInfoReceived: false))
}
#Preview("Home: reconnecting") { HomeView(model: Fixtures.home(.reconnecting(name: Fixtures.deviceName))) }
#Preview("Home: searching, demo mode hidden") {
    HomeView(model: Fixtures.home(.searching, showDemoOnHome: false))
}

#Preview("Home: unavailable, demo mode hidden") {
    HomeView(model: Fixtures.home(.unavailable, showDemoOnHome: false))
}

#Preview("Home: demo") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.demoName), isDemo: true))
}
#Preview("Home: loading") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), weeklyGoal: .loading))
}
#Preview("Home: weekly goal button") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), weeklyGoal: .setButton))
}
#Preview("Home: weekly goal progress") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), weeklyGoal: Fixtures.goalProgress))
}
#Preview("Home: weekly goal met") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), weeklyGoal: Fixtures.goalMet))
}
#Preview("Home: connected, long name") {
    HomeView(model: Fixtures.home(.connected(name: Fixtures.longDeviceName)))
}
#endif
