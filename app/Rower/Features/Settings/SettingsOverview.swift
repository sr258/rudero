import RowerKit
import SwiftUI

/// The first page of Settings (UC-32 AC1, AC2): one row per area with its current value. Plain
/// values, so the gallery shows every state; the values come from `SettingsSummary`.
struct SettingsOverview: View {
    var profile = Profile()
    var weightUnit: WeightUnit = .kg
    /// Year used for the age and HRmax; fixed in the gallery.
    var year = CurrentYear.value
    var weeklyGoal: WeeklyGoal? = nil
    var appearance = AppAppearance.system
    var autoPause = true
    var phaseSound = true
    var voice = true
    var isDemo = false
    var rememberedRowerName: String? = nil
    var strapName: String? = nil
    var strapState: StrapState = .none
    var strapHeartRate: Int? = nil
    /// The Apple Health row is hidden while `.unavailable` (UC-22 AC3).
    var healthState: HealthSettingState = .unavailable
    var iCloud = ICloudSettingsState(isOn: false)
    var version = AboutSettingsSections.appVersion
    /// Re-reads the Health permission and a pending offer when the overview appears.
    var onAppear: () -> Void = {}

    #if DEBUG
    /// Shows the Developer rows when set. The gallery leaves it nil, so no developer navigation
    /// can start from inside a gallery state.
    var openDeveloper: ((DeveloperRoute) -> Void)? = nil
    #endif

    var body: some View {
        Form {
            Section {
                NavigationLink(value: SettingsRoute.profile) {
                    Label {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(SettingsRoute.profile.title)
                            Text(verbatim: SettingsSummary.profile(profile, unit: weightUnit, year: year))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } icon: {
                        symbol(.profile)
                    }
                }
                .accessibilityIdentifier(SettingsRoute.profile.rowIdentifier)
                .overviewRowInsets()
            }
            Section {
                row(.weeklyGoal, value: SettingsSummary.weeklyGoal(weeklyGoal))
                row(.workout, value: SettingsSummary.workout(autoPause: autoPause))
                row(.sounds, value: SettingsSummary.sounds(phaseSound: phaseSound, voice: voice))
                row(.metrics, value: nil)
                row(.display, value: SettingsSummary.display(appearance))
            } header: { Text("Training").font(.footnote) }
            Section {
                row(.rower, value: SettingsSummary.rower(isDemo: isDemo, rememberedName: rememberedRowerName))
                row(.strap, value: SettingsSummary.strap(name: strapName, state: strapState, heartRate: strapHeartRate))
            } header: { Text("Devices").font(.footnote) }
            Section {
                if HealthSettingRules.showsSection(healthState) {
                    row(.health, value: SettingsSummary.health(healthState))
                }
                row(.iCloud, value: SettingsSummary.iCloud(iCloud))
            } header: { Text("Sync").font(.footnote) }
            Section {
                row(.data, value: nil)
                row(.support, value: nil)
                row(.about, value: version)
                NavigationLink {
                    PrivacyView()
                } label: {
                    Label {
                        Text("Privacy policy").lineLimit(1)
                    } icon: {
                        Image(systemName: "hand.raised").foregroundStyle(.blue)
                    }
                }
                .accessibilityIdentifier("settings.row.privacy")
                .overviewRowInsets()
            } header: { Text("App").font(.footnote) }
            #if DEBUG
            if let openDeveloper {
                DeveloperSettingsSection(openDeveloper: openDeveloper)
            }
            #endif
        }
        .formStyle(.grouped)
        // 44 pt rows (NFR-22) and compact section gaps, so the overview fits one iPhone screen (UC-32 AC1).
        .environment(\.defaultMinListRowHeight, 44)
        #if os(iOS)
        .listSectionSpacing(0)
        // No extra band under the inline title (UC-32 AC1: the overview fits the iPhone sheet).
        .contentMargins(.top, 0, for: .scrollContent)
        #endif
        .onAppear(perform: onAppear)
    }

    /// A row: symbol and title left, the value right. One line; the title keeps its width and the
    /// value truncates first (320 pt). An `HStack`, not `LabeledContent`: in a Form that moves the
    /// value below the title when it does not fit.
    private func row(_ route: SettingsRoute, value: String?) -> some View {
        NavigationLink(value: route) {
            HStack {
                Label {
                    Text(route.title).lineLimit(1)
                } icon: {
                    symbol(route)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                if let value {
                    // Shrinks a little before it truncates: "132 bpm" stays readable at 320 pt.
                    Text(verbatim: value)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier(route.rowIdentifier)
        .overviewRowInsets()
    }

    private func symbol(_ route: SettingsRoute) -> some View {
        let symbol = Self.symbol(route)
        return Image(systemName: symbol.name).foregroundStyle(symbol.color)
    }

    /// SF Symbol and tint per row (Decision 5).
    static func symbol(_ route: SettingsRoute) -> (name: String, color: Color) {
        switch route {
        case .profile: ("person.crop.circle", .gray)
        case .weeklyGoal: ("target", .orange)
        case .workout: ("pause.circle", .green)
        case .sounds: ("speaker.wave.2", .pink)
        case .metrics: ("waveform.path.ecg", .indigo)
        case .display: ("circle.lefthalf.filled", .teal)
        case .rower: ("figure.rower", .blue)
        case .strap: ("heart", .red)
        case .health: ("heart.text.square", .pink)
        case .iCloud: ("icloud", .cyan)
        case .data: ("externaldrive", .gray)
        case .support: ("cup.and.saucer", .brown)
        case .about: ("info.circle", .gray)
        }
    }
}

extension View {
    /// iOS 26 lists pad rows to about 51 pt; the overview keeps the 44 pt rows of iOS 17/18
    /// (NFR-22 minimum, `defaultMinListRowHeight`), so its 13 rows fit one iPhone sheet (UC-32 AC1).
    @ViewBuilder fileprivate func overviewRowInsets() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            listRowInsets(.vertical, 11)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if DEBUG
/// Developer rows (Debug): the overview's end on iOS, the About tab on the Mac.
struct DeveloperSettingsSection: View {
    let openDeveloper: (DeveloperRoute) -> Void

    var body: some View {
        Section {
            Button { openDeveloper(.rowerDebug) } label: { Text(verbatim: "Rower debug") }
            Button { openDeveloper(.gallery) } label: { Text(verbatim: "State gallery") }
        } header: {
            Text(verbatim: "Developer")
        }
    }
}

#Preview("Settings overview: fresh install") {
    NavigationStack { SettingsOverview().navigationTitle(Text("Settings")) }
}

#Preview("Settings overview: filled") {
    NavigationStack { SettingsPageBuilder.filledFixture.overview.navigationTitle(Text("Settings")) }
}

#Preview("Settings overview: demo") {
    NavigationStack {
        SettingsPageBuilder(isDemo: true, healthState: .off).overview.navigationTitle(Text("Settings"))
    }
}

#Preview("Settings overview: iCloud paused, strap not connected") {
    NavigationStack { SettingsPageBuilder.pausedFixture.overview.navigationTitle(Text("Settings")) }
}

#Preview("Settings overview: filled, 320 pt") {
    NavigationStack {
        SettingsPageBuilder.filledFixture.overview.navigationTitle(Text("Settings"))
    }
    .frame(width: 320, height: 568)
}

#Preview("Settings overview: developer rows") {
    NavigationStack { SettingsOverview(openDeveloper: { _ in }).navigationTitle(Text("Settings")) }
}
#endif
