#if DEBUG
import RowerKit
import SwiftUI

struct GalleryState: Identifiable {
    let id: String
    let screen: String
    let name: String
    let isLiveScreen: Bool
    /// The state needs a navigation bar and links; shown standalone (`-galleryState`) it gets its
    /// own stack. In the in-app gallery it already sits in one.
    var needsNavigation = false
    /// Snapshot frames narrower than this are skipped (the iPad-only 600 pt PiP strip would only clip).
    var minSnapshotWidth: CGFloat = 0
    let make: @MainActor () -> AnyView
}

enum GalleryCatalog {
    @MainActor static var all: [GalleryState] {
        var states = [
            GalleryState(id: "home.bluetoothOff", screen: "Home", name: "Bluetooth off", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.bluetoothOff)))
            },
            GalleryState(id: "home.notAuthorised", screen: "Home", name: "not authorised", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unauthorized)))
            },
            GalleryState(id: "home.bluetoothDeferred", screen: "Home", name: "Bluetooth deferred (Later)",
                         isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.searching, weeklyGoal: .setButton, bluetoothDeferred: true)))
            },
            GalleryState(id: "home.bluetoothDeferredCompact", screen: "Home",
                         name: "Bluetooth deferred, compact 320 pt", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.searching, weeklyGoal: .setButton, bluetoothDeferred: true))
                    .frame(width: 320, height: 568))
            },
            GalleryState(id: "home.bluetoothDeferredLandscape", screen: "Home",
                         name: "Bluetooth deferred, iPhone landscape", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.searching, weeklyGoal: Fixtures.goalProgress,
                                                       bluetoothDeferred: true))
                    .frame(width: 750, height: 300))
            },
            GalleryState(id: "home.searchingGoal", screen: "Home",
                         name: "searching with weekly goal (compact status in portrait)", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.searching, weeklyGoal: Fixtures.goalProgress)))
            },
            GalleryState(id: "home.searchingGoalSE", screen: "Home",
                         name: "searching with weekly goal, iPhone SE portrait (short buttons)", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.searching, weeklyGoal: Fixtures.goalProgress))
                    .frame(maxWidth: 375, maxHeight: 510))
            },
            GalleryState(id: "home.notAuthorisedGoalSE", screen: "Home",
                         name: "not authorised with weekly goal, iPhone SE portrait", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unauthorized, weeklyGoal: .setButton))
                    .frame(maxWidth: 375, maxHeight: 510))
            },
            GalleryState(id: "home.unsupported", screen: "Home", name: "device not supported (bike)",
                         isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unsupported(.bike), supportAddress: Fixtures.contactAddress)))
            },
            GalleryState(id: "home.unsupportedUnknown", screen: "Home", name: "device not supported (unknown type)",
                         isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unsupported(.unknown(0x99)),
                                                       supportAddress: Fixtures.contactAddress)))
            },
            GalleryState(id: "home.unsupportedNoMail", screen: "Home",
                         name: "device not supported, no contact address (link hidden)", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unsupported(.bike))))
            },
            GalleryState(id: "home.unsupportedSE", screen: "Home",
                         name: "device not supported (manual elliptical) with weekly goal, iPhone SE portrait",
                         isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unsupported(.manualElliptical), weeklyGoal: .setButton,
                                                       supportAddress: Fixtures.contactAddress))
                    .frame(maxWidth: 375, maxHeight: 510))
            },
            GalleryState(id: "home.loading", screen: "Home",
                         name: "store not ready (weekly goal card loading)", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), weeklyGoal: .loading)))
            },
            GalleryState(id: "home.unavailable", screen: "Home", name: "unavailable", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unavailable)))
            },
            GalleryState(id: "home.unavailableNoDemo", screen: "Home", name: "unavailable, demo mode hidden",
                         isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.unavailable, showDemoOnHome: false)))
            },
            GalleryState(id: "home.searchingNoDemo", screen: "Home", name: "searching, demo mode hidden",
                         isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.searching, showDemoOnHome: false)))
            },
            GalleryState(id: "home.searching", screen: "Home", name: "searching", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.searching)))
            },
            GalleryState(id: "home.choosing", screen: "Home", name: "choosing (3 rowers)", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.choosing(Fixtures.discoveredRowers))))
            },
            GalleryState(id: "home.connecting", screen: "Home", name: "connecting", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connecting(name: Fixtures.deviceName))))
            },
            GalleryState(id: "home.connectedMotorised", screen: "Home", name: "connected motorised", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName))))
            },
            GalleryState(id: "home.connectedManual", screen: "Home", name: "connected manual", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), kind: .manual)))
            },
            GalleryState(id: "home.deviceInfoMissing", screen: "Home", name: "device info missing", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), deviceInfoReceived: false)))
            },
            GalleryState(id: "home.reconnecting", screen: "Home", name: "reconnecting", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.reconnecting(name: Fixtures.deviceName))))
            },
            GalleryState(id: "home.demo", screen: "Home", name: "demo", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.demoName), isDemo: true)))
            },
            GalleryState(id: "home.connectedLongName", screen: "Home", name: "connected, long name", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.longDeviceName))))
            },
            GalleryState(id: "home.goalSet", screen: "Home", name: "weekly goal: set button", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName), weeklyGoal: .setButton)))
            },
            GalleryState(id: "home.goalProgress", screen: "Home", name: "weekly goal: progress", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName),
                                                       weeklyGoal: Fixtures.goalProgress)))
            },
            GalleryState(id: "home.goalMet", screen: "Home", name: "weekly goal: reached", isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName),
                                                       weeklyGoal: Fixtures.goalMet)))
            },
            GalleryState(id: "home.compact320", screen: "Home", name: "weekly goal: progress, compact 320 pt",
                         isLiveScreen: false) {
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.deviceName),
                                                       weeklyGoal: Fixtures.goalProgress))
                    .frame(width: 320, height: 568))
            },
            GalleryState(id: "home.landscape", screen: "Home", name: "weekly goal: progress, iPhone landscape",
                         isLiveScreen: false) {
                // iPhone 17 landscape: the height between navigation bar and tab bar.
                AnyView(HomeView(model: Fixtures.home(.connected(name: Fixtures.demoName), isDemo: true,
                                                       weeklyGoal: Fixtures.goalProgress))
                    .frame(width: 750, height: 300))
            },
            GalleryState(id: "home.goalMenu", screen: "Home", name: "weekly goal cards with \"…\" menu",
                         isLiveScreen: false) {
                // A Menu cannot be shown open in a static state; both cards show its 44 pt button.
                AnyView(VStack(spacing: 20) {
                    WeeklyGoalHomeView(state: .setButton)
                    WeeklyGoalHomeView(state: Fixtures.goalMet)
                }.padding())
            },
            GalleryState(id: "settings.overview.empty", screen: "Settings", name: "overview: fresh install",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .off).overview)
            },
            GalleryState(id: "settings.overview.filled", screen: "Settings", name: "overview: profile, goal, rower, strap 132 bpm, Health and iCloud on",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder.filledFixture.overview)
            },
            GalleryState(id: "settings.overview.demo", screen: "Settings", name: "overview: demo mode",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(rememberedRowerName: Fixtures.deviceName, isDemo: true, healthState: .off).overview)
            },
            GalleryState(id: "settings.overview.paused", screen: "Settings", name: "overview: iCloud paused, strap not connected",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder.pausedFixture.overview)
            },
            GalleryState(id: "settings.overview.compact320", screen: "Settings", name: "overview: filled, compact 320 pt",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder.filledFixture.overview.frame(width: 320, height: 568))
            },
            GalleryState(id: "settings.workout", screen: "Settings", name: "Workout page: auto-pause on",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder().page(.workout))
            },
            GalleryState(id: "settings.about", screen: "Settings", name: "About page",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder().page(.about))
            },
            // Mac settings window tabs (S11b Decision 15) at the window's 520 pt width.
            GalleryState(id: "settings.mac.training", screen: "Settings", name: "Mac tab Training: goal 20 km, workout, sounds, metrics",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(MacSettingsTabContent(tab: .training, pages: .filledFixture).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.display", screen: "Settings", name: "Display page: system, PiP dark",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder().page(.display))
            },
            GalleryState(id: "settings.display.likeApp", screen: "Settings", name: "Display page: app light, PiP like app",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(appearance: .light, pipAppearance: .likeApp).page(.display))
            },
            GalleryState(id: "settings.display.wide", screen: "Settings", name: "Display page: iPad, PiP format wide",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(pipFormat: .wide, showsPipFormat: true).page(.display))
            },
            GalleryState(id: "settings.mac.display", screen: "Settings", name: "Mac tab Display: appearance dark",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(MacSettingsTabContent(tab: .display, pages: SettingsPageBuilder(appearance: .dark)).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.mac.profile", screen: "Settings", name: "Mac tab Profile: filled",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(MacSettingsTabContent(tab: .profile, pages: .filledFixture).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.mac.devices", screen: "Settings", name: "Mac tab Devices: rower and strap connected, straps nearby",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(MacSettingsTabContent(tab: .devices, pages: .macDevicesFixture).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.mac.iCloud", screen: "Settings", name: "Mac tab iCloud: on",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(MacSettingsTabContent(tab: .iCloud, pages: .filledFixture).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.mac.data", screen: "Settings", name: "Mac tab Data: sync off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(MacSettingsTabContent(tab: .data, pages: SettingsPageBuilder()).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.mac.about", screen: "Settings", name: "Mac tab About",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(MacSettingsTabContent(tab: .about, pages: SettingsPageBuilder()).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.mac.support", screen: "Settings", name: "Mac tab Support: three tips",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SupportView(products: FakeTipProducts.three).frame(width: 520, height: 620))
            },
            GalleryState(id: "settings.weeklyGoalOff", screen: "Settings", name: "overview: weekly goal off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder().overview)
            },
            GalleryState(id: "settings.weeklyGoalDistance", screen: "Settings", name: "overview: weekly goal 20 km",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(weeklyGoal: .distance(km: 20)).overview)
            },
            GalleryState(id: "goalSheet.off", screen: "Weekly goal", name: "off", isLiveScreen: false) {
                AnyView(WeeklyGoalForm())
            },
            GalleryState(id: "goalSheet.distance", screen: "Weekly goal", name: "distance", isLiveScreen: false) {
                AnyView(WeeklyGoalForm(goal: .distance(km: 20)))
            },
            GalleryState(id: "goalSheet.time", screen: "Weekly goal", name: "time, hidden on Home", isLiveScreen: false) {
                AnyView(WeeklyGoalForm(goal: .time(minutes: 120), showOnHome: false))
            },
            GalleryState(id: "goalSheet.workouts", screen: "Weekly goal", name: "workouts", isLiveScreen: false) {
                AnyView(WeeklyGoalForm(goal: .workouts(3)))
            },
            GalleryState(id: "settings.rower.none", screen: "Settings", name: "Rower page: none remembered",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder().page(.rower))
            },
            GalleryState(id: "settings.rower.connected", screen: "Settings", name: "Rower page: remembered, connected",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(rememberedRowerName: Fixtures.deviceName,
                                            rowerConnection: .connected(name: Fixtures.deviceName)).page(.rower))
            },
            GalleryState(id: "settings.rower.notConnected", screen: "Settings", name: "Rower page: remembered, not connected",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(rememberedRowerName: Fixtures.deviceName).page(.rower))
            },
            GalleryState(id: "settings.demoOn", screen: "Settings", name: "Rower page: demo on",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(rememberedRowerName: Fixtures.deviceName, isDemo: true).page(.rower))
            },
            GalleryState(id: "settings.demoSection", screen: "Settings", name: "Rower page: show demo mode on Home off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(showDemoOnHome: false).page(.rower))
            },
            GalleryState(id: "settings.autoPauseOff", screen: "Settings", name: "Workout page: auto-pause off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(autoPause: false).page(.workout))
            },
            GalleryState(id: "settings.strokeRateConsole", screen: "Settings", name: "Metrics page: stroke rate console, smoothed",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(strokeRateSource: .consoleSmoothed).page(.metrics))
            },
            GalleryState(id: "settings.announcements", screen: "Settings", name: "Sounds & Voice page: both off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(phaseSound: false, voice: false).page(.sounds))
            },
            GalleryState(id: "settings.profileEmpty", screen: "Settings", name: "Profile page: empty",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder().page(.profile))
            },
            GalleryState(id: "settings.deleteDisabled", screen: "Settings", name: "Data page: delete disabled during session",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(canDeleteAllData: false).page(.data))
            },
            GalleryState(id: "settings.profileFilled", screen: "Settings", name: "Profile page: filled, zones",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(profile: Fixtures.profile, year: Fixtures.profileYear).page(.profile))
            },
            GalleryState(id: "settings.metrics.estimate", screen: "Settings", name: "Metrics page: calories heart rate estimate",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(profile: Fixtures.profile, year: Fixtures.profileYear,
                                            calorieSource: .estimate).page(.metrics))
            },
            GalleryState(id: "settings.metrics.console", screen: "Settings", name: "Metrics page: calories console",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(profile: Fixtures.profile, year: Fixtures.profileYear,
                                            calorieSource: .console).page(.metrics))
            },
            GalleryState(id: "settings.metrics.unavailable", screen: "Settings", name: "Metrics page: calorie estimate unavailable, weight and sex missing",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(profile: Profile(birthYear: 1980), year: Fixtures.profileYear).page(.metrics))
            },
            GalleryState(id: "settings.profileLb", screen: "Settings", name: "Profile page: pounds",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(profile: Fixtures.profile, weightUnit: .lb, year: Fixtures.profileYear).page(.profile))
            },
            GalleryState(id: "onboarding.welcome", screen: "Onboarding", name: "welcome", isLiveScreen: false) {
                AnyView(OnboardingWelcomeView())
            },
            GalleryState(id: "onboarding.bluetooth", screen: "Onboarding", name: "Bluetooth", isLiveScreen: false) {
                AnyView(OnboardingBluetoothView())
            },
            GalleryState(id: "onboarding.bluetoothWaiting", screen: "Onboarding", name: "Bluetooth, waiting for the dialog",
                         isLiveScreen: false) {
                AnyView(OnboardingBluetoothView(isBusy: true))
            },
            GalleryState(id: "onboarding.compact320bluetooth", screen: "Onboarding", name: "Bluetooth, compact 320 pt",
                         isLiveScreen: false) {
                AnyView(OnboardingBluetoothView().frame(width: 320, height: 640))
            },
            GalleryState(id: "onboarding.privacy", screen: "Onboarding", name: "privacy policy", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(PrivacyView())
            },
            GalleryState(id: "onboarding.profile", screen: "Onboarding", name: "profile", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(OnboardingProfileView(profile: Fixtures.profile, weightUnit: .kg, year: Fixtures.profileYear))
            },
            GalleryState(id: "onboarding.compact320profile", screen: "Onboarding", name: "profile, compact 320 pt",
                         isLiveScreen: false, needsNavigation: true) {
                // 320 pt widths exist as iPad Split View and Slide Over, which are tall: width only.
                AnyView(OnboardingProfileView(profile: Fixtures.profile, weightUnit: .lb, year: Fixtures.profileYear)
                    .frame(width: 320))
            },
            GalleryState(id: "onboarding.health", screen: "Onboarding", name: "Apple Health", isLiveScreen: false) {
                AnyView(OnboardingHealthView())
            },
            GalleryState(id: "onboarding.compact320health", screen: "Onboarding", name: "Apple Health, compact 320 pt",
                         isLiveScreen: false) {
                AnyView(OnboardingHealthView().frame(width: 320, height: 640))
            },
            GalleryState(id: "onboarding.healthEnableFailed", screen: "Onboarding", name: "Apple Health, permission request failed",
                         isLiveScreen: false) {
                AnyView(OnboardingHealthView(enableFailed: true))
            },
            GalleryState(id: "settings.compact320profile", screen: "Settings", name: "Profile page: filled, compact 320 pt",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(profile: Fixtures.profile, year: Fixtures.profileYear).page(.profile)
                    .frame(width: 320, height: 568))
            },
            GalleryState(id: "settings.deleteFailed", screen: "Settings", name: "Data page: delete all data failed (alert)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder().page(.data)
                    .deleteFailedAlert(message: "The operation couldn't be completed. (disk full)", onDismiss: {}))
            },
            GalleryState(id: "settings.deleteConfirm", screen: "Settings", name: "Data page: delete all data confirmation, sync off (alert)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(confirmsDeleteOnAppear: .deleteAll).page(.data))
            },
            GalleryState(id: "settings.deleteConfirmAllDevices", screen: "Settings", name: "Data page: delete data on all devices confirmation (alert)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(confirmsDeleteOnAppear: .allDevices,
                                            iCloud: ICloudSettingsState(account: .available, isOn: true)).page(.data))
            },
            GalleryState(id: "settings.deleteConfirmReset", screen: "Settings", name: "Data page: reset this device confirmation (alert)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(confirmsDeleteOnAppear: .resetThisDevice,
                                            iCloud: ICloudSettingsState(account: .available, isOn: true)).page(.data))
            },
            GalleryState(id: "settings.deleteChoicesSyncOn", screen: "Settings", name: "Data page with sync on: two actions",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(account: .available, isOn: true)).page(.data))
            },
            GalleryState(id: "settings.deletingAll", screen: "Settings", name: "Data page: delete all data running (progress)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(deletingAllData: .deleteAll).page(.data))
            },
            GalleryState(id: "settings.deletingReset", screen: "Settings", name: "Data page: reset this device running (progress)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(deletingAllData: .resetThisDevice,
                                            iCloud: ICloudSettingsState(account: .available, isOn: true)).page(.data))
            },
            GalleryState(id: "profile.sexMenu320", screen: "Settings", name: "profile: sex menu, 320 pt",
                         isLiveScreen: false) {
                AnyView(Form {
                    ProfileSexRow(sex: .notSpecified) { _ in }
                    MetricsSettingsSections(calorieSource: .console, profile: Profile(birthYear: 1980),
                                            year: Fixtures.profileYear)
                }.frame(width: 320, height: 700))
            },
            GalleryState(id: "settings.healthOff", screen: "Settings", name: "Apple Health page: off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .off, healthNeedsExplanation: true).page(.health))
            },
            GalleryState(id: "settings.healthOn", screen: "Settings", name: "Apple Health page: on",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .on).page(.health))
            },
            GalleryState(id: "settings.healthDenied", screen: "Settings", name: "Apple Health page: denied (footer)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .denied).page(.health))
            },
            GalleryState(id: "settings.healthUnavailable", screen: "Settings", name: "overview: Apple Health unavailable (row hidden)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .unavailable).overview)
            },
            GalleryState(id: "health.explanation", screen: "Apple Health", name: "explanation sheet", isLiveScreen: false) {
                AnyView(HealthExplanationView())
            },
            GalleryState(id: "health.backfillOffer", screen: "Apple Health", name: "earlier workouts offer (12)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .on).page(.health)
                    .healthBackfillAlert(count: 12, onBackfill: {}, onDecline: {}))
            },
            GalleryState(id: "settings.strapConnected", screen: "Settings", name: "strap page: connected",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(strapName: Fixtures.strapName, strapState: .connected, strapHeartRate: 132)
                    .page(.strap))
            },
            GalleryState(id: "settings.strapConnecting", screen: "Settings", name: "strap page: connecting",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(strapName: Fixtures.strapName, strapState: .connecting).page(.strap))
            },
            GalleryState(id: "settings.strap.none", screen: "Settings", name: "strap page: none remembered",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(strapDiscovered: Fixtures.discoveredStraps).page(.strap))
            },
            GalleryState(id: "settings.healthEnableFailed", screen: "Settings", name: "Apple Health page: permission request failed",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .off, healthNeedsExplanation: true).page(.health)
                    .healthEnableFailedAlert(isPresented: true, onDismiss: {}))
            },
            GalleryState(id: "settings.icloudOff", screen: "Settings", name: "iCloud page: sync off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState()).page(.iCloud))
            },
            GalleryState(id: "settings.icloudOn", screen: "Settings", name: "iCloud page: sync on",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(isOn: true)).page(.iCloud))
            },
            GalleryState(id: "settings.icloudNoAccount", screen: "Settings", name: "iCloud page: no account",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(account: .noAccount)).page(.iCloud))
            },
            GalleryState(id: "settings.icloudPaused", screen: "Settings", name: "iCloud page: paused, account gone",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(account: .noAccount, isOn: true)).page(.iCloud))
            },
            GalleryState(id: "settings.icloudUnavailable", screen: "Settings", name: "iCloud page: paused, not available at launch",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(isOn: true, launchError: true)).page(.iCloud))
            },
            GalleryState(id: "settings.icloudQuotaFull", screen: "Settings", name: "iCloud page: storage full, uploads rejected",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(isOn: true, uploadProblem: .quotaExceeded)).page(.iCloud))
            },
            GalleryState(id: "settings.icloudTurnedOff", screen: "Settings", name: "iCloud page: just turned off",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(justTurnedOff: true)).page(.iCloud))
            },
            GalleryState(id: "settings.icloudConsent", screen: "Settings", name: "iCloud consent sheet",
                         isLiveScreen: false) {
                AnyView(ICloudConsentView())
            },
            GalleryState(id: "settings.icloudConsent320", screen: "Settings", name: "iCloud consent sheet, 320 pt",
                         isLiveScreen: false) {
                AnyView(ICloudConsentView().frame(width: 320, height: 568))
            },
            GalleryState(id: "settings.icloudEnableFailed", screen: "Settings", name: "iCloud page: turning on failed (alert)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(iCloud: ICloudSettingsState(enableFailed: true)).page(.iCloud)
                    .iCloudEnableFailedAlert(isPresented: true, onDismiss: {}))
            },
            GalleryState(id: "home.tipNote", screen: "Home", name: "tip note after the 10th workout (alert)",
                         isLiveScreen: false) {
                AnyView(Text(verbatim: "").tipNoteAlert(isPresented: .constant(true), onSupport: {}))
            },
            GalleryState(id: "support.loaded", screen: "Support", name: "three tips", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(products: FakeTipProducts.three))
            },
            GalleryState(id: "support.loading", screen: "Support", name: "loading", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(state: .loading, products: []))
            },
            GalleryState(id: "support.restricted", screen: "Support", name: "purchases turned off", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(state: .restricted, products: []))
            },
            GalleryState(id: "support.unavailable", screen: "Support", name: "App Store not reachable", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(state: .unavailable, products: []))
            },
            GalleryState(id: "support.pending", screen: "Support", name: "waiting for approval", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(state: .pending, products: FakeTipProducts.three))
            },
            GalleryState(id: "support.purchasing", screen: "Support", name: "purchase running", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(state: .purchasing(TipProduct.mediumID), products: FakeTipProducts.three))
            },
            GalleryState(id: "support.loaded320", screen: "Support", name: "three tips, compact 320 pt", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(products: FakeTipProducts.three).frame(width: 320))
            },
            GalleryState(id: "support.thanks", screen: "Support", name: "thank-you alert", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SupportView(products: FakeTipProducts.three, thanks: true))
            },
            GalleryState(id: "settings.support", screen: "Settings", name: "overview: Support the App row (sync on)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(SettingsPageBuilder(healthState: .off, iCloud: ICloudSettingsState(isOn: true)).overview)
            },
            GalleryState(id: "strapPicker.searching", screen: "Strap picker", name: "searching", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SettingsPageBuilder().page(.strap))
            },
            GalleryState(id: "strapPicker.list", screen: "Strap picker", name: "3 straps (one unnamed)", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SettingsPageBuilder(strapName: Fixtures.strapName, strapState: .connected, strapHeartRate: 132,
                                            strapDiscovered: Fixtures.discoveredStraps,
                                            strapSelectedID: Fixtures.discoveredStraps[0].id).page(.strap))
            },
            GalleryState(id: "strapPicker.bluetoothOff", screen: "Strap picker", name: "Bluetooth off", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(SettingsPageBuilder(strapState: .bluetoothOff).page(.strap))
            },
            GalleryState(id: "picker.solo", screen: "Target picker", name: "solo, newest recent selected", isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets))
            },
            GalleryState(id: "picker.caloriesEstimate", screen: "Target picker", name: "calorie tiles on the estimate",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets + [.calories(150)], initialKind: .calories)
                    .environment(\.calorieSource, .estimate))
            },
            GalleryState(id: "picker.caloriesEstimate320", screen: "Target picker",
                         name: "calorie tiles on the estimate, compact 320 pt", isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets + [.calories(150)], initialKind: .calories)
                    .environment(\.calorieSource, .estimate).frame(width: 320, height: 568))
            },
            GalleryState(id: "picker.soloNoRecents", screen: "Target picker", name: "solo, no recents, nothing selected",
                         isLiveScreen: false) {
                AnyView(TargetPickerView())
            },
            GalleryState(id: "picker.time", screen: "Target picker", name: "time presets with recents", isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, initialKind: .time))
            },
            GalleryState(id: "picker.customTyped", screen: "Target picker", name: "custom value typed and selected",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, initialCustomText: "1750"))
            },
            GalleryState(id: "picker.opponentPersonalBest", screen: "Target picker", name: "opponent: personal best",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                                         initialOpponent: .personalBest))
            },
            GalleryState(id: "picker.opponentEarlier", screen: "Target picker", name: "opponent: earlier workout",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                                         initialOpponent: .earlierWorkout))
            },
            GalleryState(id: "picker.personalBestSelected", screen: "Target picker",
                         name: "opponent: personal best, one selected", isLiveScreen: false) {
                AnyView(TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                                         initialOpponent: .personalBest, initialReference: Fixtures.pickerBestID()))
            },
            GalleryState(id: "picker.compact320PersonalBest", screen: "Target picker",
                         name: "opponent: personal best, selected, compact 320 pt", isLiveScreen: false) {
                AnyView(TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                                         initialOpponent: .personalBest, initialReference: Fixtures.pickerBestID())
                    .frame(width: 320, height: 568))
            },
            GalleryState(id: "picker.steadyPace", screen: "Target picker", name: "opponent: steady pace",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, references: Fixtures.statisticsSummaries(),
                                         fixedPace: 135, initialOpponent: .fixedPace))
            },
            GalleryState(id: "picker.compact320", screen: "Target picker", name: "demo presets with recents, compact 320 pt",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, isDemo: true).frame(width: 320, height: 568))
            },
            GalleryState(id: "picker.compact320FixedPace", screen: "Target picker", name: "opponent: fixed pace, compact 320 pt",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, references: Fixtures.statisticsSummaries(),
                                         fixedPace: 135, initialOpponent: .fixedPace)
                    .frame(width: 320, height: 568))
            },
            GalleryState(id: "picker.compact320Strokes", screen: "Target picker", name: "strokes presets, compact 320 pt",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, initialKind: .strokes).frame(width: 320, height: 568))
            },
            GalleryState(id: "picker.padSheet", screen: "Target picker", name: "with recents, iPad form sheet",
                         isLiveScreen: false) {
                // iPad form sheet (measured 580 × 660 pt on every iPad) below its 64 pt navigation bar.
                AnyView(TargetPickerView(recents: Fixtures.recentTargets).frame(width: 580, height: 596))
            },
            GalleryState(id: "picker.landscape", screen: "Target picker", name: "with recents, iPhone landscape",
                         isLiveScreen: false) {
                // iPhone 17 landscape sheet: the height below the navigation bar.
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, references: Fixtures.statisticsSummaries())
                    .frame(width: 750, height: 320))
            },
            GalleryState(id: "picker.landscapeSteadyPace", screen: "Target picker", name: "steady pace, iPhone landscape",
                         isLiveScreen: false) {
                AnyView(TargetPickerView(recents: Fixtures.recentTargets, references: Fixtures.statisticsSummaries(),
                                         fixedPace: 135, initialOpponent: .fixedPace)
                    .frame(width: 750, height: 320))
            },
            GalleryState(id: "picker.landscapePersonalBest", screen: "Target picker",
                         name: "personal best, iPhone landscape", isLiveScreen: false) {
                AnyView(TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                                         initialOpponent: .personalBest, initialReference: Fixtures.pickerBestID())
                    .frame(width: 750, height: 320))
            },
            GalleryState(id: "picker.landscapeEarlier", screen: "Target picker",
                         name: "earlier workout, iPhone landscape", isLiveScreen: false) {
                AnyView(TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                                         initialOpponent: .earlierWorkout).frame(width: 750, height: 320))
            },
            GalleryState(id: "picker.typeMenu", screen: "Target picker", name: "type control as menu, accessibility text size",
                         isLiveScreen: false) {
                AnyView(TargetPickerView().environment(\.dynamicTypeSize, .accessibility3))
            },
            GalleryState(id: "rowerDebug.motorised", screen: "Rower debug", name: "motorised with data", isLiveScreen: false) {
                AnyView(RowerDebugView(device: PreviewRower.motorised, isDemo: true))
            },
            GalleryState(id: "rowerDebug.manual", screen: "Rower debug", name: "manual rower", isLiveScreen: false) {
                AnyView(RowerDebugView(device: PreviewRower.manual, isDemo: false))
            },
            GalleryState(id: "rowerDebug.afterCounterReset", screen: "Rower debug", name: "after counter reset", isLiveScreen: false) {
                AnyView(RowerDebugView(device: PreviewRower.afterCounterReset, isDemo: false))
            },
            GalleryState(id: "rowerDebug.noData", screen: "Rower debug", name: "no data", isLiveScreen: false) {
                AnyView(RowerDebugView(device: PreviewRower.noData, isDemo: false))
            },
        ]
        states += liveStates
        states += [
            GalleryState(id: "live.caloriesEstimate", screen: "Live", name: "calorie target on the estimate",
                         isLiveScreen: true) { AnyView(LiveView(model: Fixtures.calorieLive())) },
        ]
        states += intervalAndProgramStates
        states += historyStates
        states += statisticsStates
        states += backupStates
        states += pipStates
        return states
    }

    @MainActor private static var pipStates: [GalleryState] {
        let states: [(String, String, Fixtures.PiPState)] = [
            ("running", "running, distance target", .running), ("paused", "paused", .paused),
            ("connectionLost", "connection lost", .connectionLost),
            ("interval", "interval workout", .interval), ("program", "resistance program", .program),
            ("ghost", "race against a ghost", .ghost), ("justRow", "Just row (no bar)", .justRow),
            ("targetReached", "target reached", .targetReached), ("cooldown", "cooldown", .cooldown),
            ("manual", "manual rower (no level bar)", .manual),
            ("zoneHero", "heart rate zone badge at the hero", .zoneHero),
            ("zoneSecondary", "heart rate zone badge in a value", .zoneSecondary),
        ]
        let levels: [(String, String, Int)] = [
            ("levelLowest", "lowest level (pointer at the bottom)", 1),
            ("levelHighest", "highest level (pointer at the top)", 24),
        ]
        let phone = states.map { id, name, state in
            GalleryState(id: "pip.phone.\(id)", screen: "Picture in Picture", name: "iPhone: \(name)",
                         isLiveScreen: true) {
                AnyView(PiPContentView(content: Fixtures.pip(state), variant: .phone))
            }
        }
        // The iPad's wide strip (S11c Decision 14).
        let wideStates: [(String, String, Fixtures.PiPState)] = [
            ("running", "running, distance target", .running),
            ("zone", "heart rate zone badge in a value", .zoneSecondary),
            ("zoneHero", "heart rate zone badge at the hero", .zoneHero),
            ("paused", "paused", .paused), ("connectionLost", "connection lost", .connectionLost),
            ("program", "resistance program", .program), ("interval", "interval workout", .interval),
            ("ghost", "race against a ghost", .ghost), ("targetReached", "target reached", .targetReached),
            ("cooldown", "cooldown", .cooldown), ("noLevel", "manual rower (no level bar)", .manual),
        ]
        let wide = wideStates.map { id, name, state in
            GalleryState(id: "pip.wide.\(id)", screen: "Picture in Picture", name: "Wide: \(name)",
                         isLiveScreen: true, minSnapshotWidth: PiPContentView.size(.wide).width) {
                AnyView(PiPContentView(content: Fixtures.pip(state), variant: .wide))
            }
        }
        return states.map { id, name, state in
            GalleryState(id: "pip.\(id)", screen: "Picture in Picture", name: name, isLiveScreen: true) {
                AnyView(PiPContentView(content: Fixtures.pip(state)))
            }
        } + phone + wide + levels.map { id, name, level in
            GalleryState(id: "pip.\(id)", screen: "Picture in Picture", name: name, isLiveScreen: true) {
                AnyView(PiPContentView(content: Fixtures.pipLevel(level, range: 1...24)))
            }
        }
    }

    @MainActor private static var intervalAndProgramStates: [GalleryState] {
        let range = 1...24
        let mountain = ResistanceProgram.classic[0]
        return [
            GalleryState(id: "intervals.list", screen: "Intervals", name: "list (2 own + presets)", isLiveScreen: false) {
                AnyView(IntervalListView(saved: Fixtures.savedIntervals))
            },
            GalleryState(id: "intervals.listEmpty", screen: "Intervals", name: "presets only", isLiveScreen: false) {
                AnyView(IntervalListView())
            },
            GalleryState(id: "intervals.editorTime", screen: "Intervals", name: "editor, timed", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(IntervalEditorView(workout: .new))
            },
            GalleryState(id: "intervals.editorDistanceLevels", screen: "Intervals", name: "editor, distance and levels",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(IntervalEditorView(workout: Fixtures.distanceIntervals))
            },
            GalleryState(id: "intervals.editorManual", screen: "Intervals", name: "editor, manual rower (no levels)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(IntervalEditorView(workout: Fixtures.distanceIntervals, showsLevels: false))
            },
            GalleryState(id: "programs.list", screen: "Programs", name: "list", isLiveScreen: false) {
                AnyView(ProgramListView(levelRange: range))
            },
            GalleryState(id: "programs.setup", screen: "Programs", name: "setup", isLiveScreen: false,
                         needsNavigation: true) {
                AnyView(ProgramSetupView(program: mountain, levelRange: range,
                                         initial: ProgramRun(programID: 0, minutes: 15, peakLevel: 12)))
            },
            GalleryState(id: "programs.setupHighPeak", screen: "Programs", name: "setup, highest level 24",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(ProgramSetupView(program: mountain, levelRange: range,
                                         initial: ProgramRun(programID: 0, minutes: 15, peakLevel: 24)))
            },
        ]
    }

    /// Settings → Developer → Backup (S09 C6), every phase.
    @MainActor private static var backupStates: [GalleryState] {
        func backup(_ id: String, _ name: String, _ content: BackupSectionContent) -> GalleryState {
            GalleryState(id: "backup.\(id)", screen: "Backup", name: name, isLiveScreen: false) {
                AnyView(Form { content }.formStyle(.grouped))
            }
        }
        return [
            backup("idle", "idle", BackupSectionContent(phase: .idle)),
            backup("restoreDisabled", "restore disabled during session",
                   BackupSectionContent(phase: .idle, canRestore: false)),
            backup("exporting", "exporting", BackupSectionContent(phase: .exporting)),
            backup("exported", "exported, share", BackupSectionContent(phase: .exported(Fixtures.backupExport))),
            backup("reading", "checking the file", BackupSectionContent(phase: .reading)),
            backup("confirm", "confirm restore", BackupSectionContent(phase: .confirming(Fixtures.backupInfo))),
            backup("restoring", "restoring", BackupSectionContent(phase: .restoring)),
            backup("error", "error (nothing changed)",
                   BackupSectionContent(phase: .idle,
                                        message: "Nothing was changed. \(BackupError.unsupportedVersion(2))")),
            backup("restored", "restored",
                   BackupSectionContent(phase: .idle, message: BackupTexts.restored(Fixtures.backupInfo))),
        ]
    }

    @MainActor private static var statisticsStates: [GalleryState] {
        func stats(_ id: String, _ name: String, period: StatsPeriod = .week, metric: StatsMetric = .distance,
                   containing date: Date? = nil, withBests: Bool = true, empty: Bool = false,
                   loading: Bool = false, withPage: Bool = true, width: CGFloat? = nil) -> GalleryState {
            GalleryState(id: "statistics.\(id)", screen: "Statistics", name: name, isLiveScreen: false,
                         needsNavigation: true) {
                let view = StatisticsView(
                    page: empty || !withPage ? nil : Fixtures.statisticsPage(period, containing: date, withBests: withBests),
                    bests: empty || !withBests ? [] : Fixtures.statisticsBests(), hasWorkouts: !empty,
                    period: .constant(period), metric: .constant(metric), isLoading: loading)
                // Width only: a fixed height above the screen's pushed the top under the navigation bar.
                if let width { return AnyView(view.frame(width: width)) }
                return AnyView(view)
            }
        }
        return [
            stats("empty", "no workouts", empty: true),
            stats("loading", "loading the saved workouts", empty: true, loading: true),
            stats("week", "current week, distance"),
            // Without the period page the personal best list starts at the top of the frame.
            stats("bestsPerLevel", "personal bests per level (no period page)", withPage: false),
            stats("month", "current month, time", period: .month, metric: .time),
            stats("year", "current year, workouts", period: .year, metric: .workouts),
            stats("firstPeriod", "first workout's month, calories", period: .month, metric: .calories,
                  containing: .distantPast),
            stats("week320", "current week, compact 320 pt", width: 320),
            GalleryState(id: "statistics.calorieEstimate", screen: "Statistics",
                         name: "calories on the estimate, bests per source", isLiveScreen: false, needsNavigation: true) {
                let summaries = Fixtures.statisticsCalorieSummaries()
                return AnyView(StatisticsView(
                    page: PeriodTotals.page(summaries, period: .month, containing: Fixtures.statisticsNow,
                                            now: Fixtures.statisticsNow, calendar: .current, source: .estimate),
                    bests: PersonalBests.compute(summaries, levels: Fixtures.statisticsCalorieLevels(summaries)),
                    hasWorkouts: true, period: .constant(.month), metric: .constant(.calories), isLoading: false)
                    .environment(\.calorieSource, .estimate))
            },
            stats("noBests", "no personal best yet (no period page)", withBests: false, withPage: false),
            GalleryState(id: "statistics.progression", screen: "Statistics", name: "progression (2,000 m, level 10)",
                         isLiveScreen: false, needsNavigation: true) {
                AnyView(PersonalBestProgressionView(best: Fixtures.progressionBest()))
            },
        ]
    }

    @MainActor private static var historyStates: [GalleryState] {
        func history(_ id: String, _ name: String, sections: [HistorySection], filter: WorkoutType = .all,
                     isDemo: Bool = false, loading: Bool = false, width: CGFloat? = nil,
                     calorieSource: CalorieSource = .console) -> GalleryState {
            GalleryState(id: "history.\(id)", screen: "History", name: name, isLiveScreen: false,
                         needsNavigation: true) {
                let view = HistoryListView(sections: sections, filter: .constant(filter), isDemo: isDemo,
                                           isLoading: loading)
                    .navigationDestination(for: UUID.self) { _ in
                        let w = Fixtures.detail()
                        WorkoutDetailView(summary: w.summary, samples: w.samples, axis: .constant(.time))
                    }
                    .environment(\.calorieSource, calorieSource)
                if let width { return AnyView(view.frame(width: width, height: 640)) }
                return AnyView(view)
            }
        }
        func detail(_ id: String, _ name: String, _ workout: DemoWorkoutGenerator.Workout,
                    axis: ChartAxis = .time, canRowAgain: Bool = true, isDemo: Bool = false,
                    isLoading: Bool = false, zones: HeartRateZones? = nil, width: CGFloat? = nil,
                    showsRace: Bool = false, cooldownSamples: [WorkoutSample] = [],
                    calorieSource: CalorieSource = .console) -> GalleryState {
            GalleryState(id: "detail.\(id)", screen: "Workout detail", name: name, isLiveScreen: false,
                         needsNavigation: true) {
                let view = WorkoutDetailView(summary: workout.summary, samples: workout.samples, cooldownSamples: cooldownSamples,
                                             isLoading: isLoading,
                                             canRowAgain: canRowAgain, isDemo: isDemo, zones: zones, axis: .constant(axis),
                                             showsRace: showsRace)
                    .environment(\.calorieSource, calorieSource)
                if let width { return AnyView(view.frame(width: width, height: 640)) }
                return AnyView(view)
            }
        }
        let deleteConfirmHealth = GalleryState(
            id: "history.deleteConfirmHealth", screen: "History", name: "delete confirmation with Health note",
            isLiveScreen: false, needsNavigation: true) {
            let w = Fixtures.detail()
            return AnyView(WorkoutDetailView(summary: w.summary, samples: w.samples, axis: .constant(.time),
                                             deletesFromHealth: true, showsDeleteConfirmation: true))
        }
        return [
            detail("typical", "typical", Fixtures.detail()),
            detail("calorieEstimate", "calorie estimate with a cooldown",
                   DemoWorkoutGenerator.Workout(summary: Fixtures.calorieSummary(estimate: true, cooldown: true),
                                                samples: Fixtures.detail().samples),
                   cooldownSamples: Fixtures.cooldownSamples(), calorieSource: .estimate),
            detail("calorieNoEstimate", "estimate chosen, none stored",
                   DemoWorkoutGenerator.Workout(summary: Fixtures.calorieSummary(estimate: false, source: nil),
                                                samples: Fixtures.detail().samples),
                   calorieSource: .estimate),
            detail("cooldown", "with a cooldown section", DemoWorkoutGenerator.Workout(summary: Fixtures.summaryWithCooldown(), samples: Fixtures.detail().samples),
                   cooldownSamples: Fixtures.cooldownSamples()),
            detail("loading", "loading (Export disabled)",
                   DemoWorkoutGenerator.Workout(summary: Fixtures.summary(), samples: []), isLoading: true),
            detail("flatPace", "flat pace (no repeated y labels)", Fixtures.detail(flatPace: true)),
            detail("paceGap", "pace gap (pause)", Fixtures.detail(paceGap: true)),
            detail("twoHours", "2 hours (7,200 samples)", Fixtures.detail(twoHours: true)),
            detail("noHeartRate", "no heart rate", Fixtures.detail(heartRate: false)),
            detail("manualRower", "manual rower, no level", Fixtures.detail(level: false), canRowAgain: false),
            detail("distanceAxis", "distance axis", Fixtures.detail(), axis: .distance),
            detail("zoneBands", "zone bands and time in zones", Fixtures.detail(), zones: Fixtures.zones),
            detail("zoneBands320", "zone bands, compact 320 pt", Fixtures.detail(), zones: Fixtures.zones, width: 320),
            detail("zonesNoProfile", "no profile (no zones)", Fixtures.detail()),
            detail("compact320", "compact 320 pt", Fixtures.detail(), width: 320),
            detail("demo", "demo example", Fixtures.detail(), isDemo: true),
            detail("raceThisWorkout", "Race this workout", Fixtures.raceDetail(), showsRace: true),
            detail("intervals", "intervals, work-phase table", Fixtures.intervalDetail()),
            detail("intervalsCompact320", "intervals, compact 320 pt", Fixtures.intervalDetail(), width: 320),
            detail("program", "program (splits)", Fixtures.programDetail()),
            history("empty", "empty", sections: []),
            history("loading", "loading the saved workouts", sections: [], loading: true),
            history("filterEmpty", "filter without results", sections: [], filter: .calories),
            history("weeks", "three weeks", sections: Fixtures.historySections()),
            history("calorieEstimate", "calorie targets on the estimate and the console",
                    sections: HistorySection.group([Fixtures.calorieSummary(estimate: true),
                                                    Fixtures.calorieSummary(estimate: false, source: .console, number: 2)]),
                    calorieSource: .estimate),
            history("filterIntervals", "filter: intervals", sections: Fixtures.historySections(types: .intervals),
                    filter: .intervals),
            history("demo", "demo examples", sections: Fixtures.historySections(), isDemo: true),
            history("compact320", "compact 320 pt, demo", sections: Fixtures.historySections(), isDemo: true, width: 320),
            deleteConfirmHealth,
        ]
    }

    /// Landscape rails layout (S09 C9): each state full size (the layout of the device or window it runs
    /// on, the rails one on a landscape iPhone) and in an iPhone SE landscape frame of 667 x 375 pt.
    @MainActor private static var landscapeStates: [GalleryState] {
        var ghostDemo = Fixtures.ghostLive(lead: -8, own: 0.4, ghost: 0.42)
        ghostDemo.isDemo = true
        // Heart rate in the second small slot, so the zone badge of the rails layout shows.
        var justRow = Fixtures.live(Fixtures.snapshot(heartRate: 140), heartRateZone: 3, heartRateSource: .strap)
        justRow.compactSecondary = [.time, .heartRate, .pace]
        let models: [(String, String, LiveModel)] = [
            ("JustRow", "just row, heart rate zone 3", justRow),
            ("Target", "target 2,000 m",
             Fixtures.live(Fixtures.snapshot(distance: 800, target: .distance(meters: 2_000), progress: 0.4, remaining: 1_200))),
            ("Ghost", "ghost behind, demo", ghostDemo),
            ("Intervals", "intervals, rest countdown",
             Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalRestCountdown, level: 4))),
            ("Program", "program", Fixtures.live(Fixtures.programSnapshot(Fixtures.programStatus))),
            ("ConnectionLost", "connection lost, target",
             Fixtures.live(Fixtures.snapshot(phase: .paused(.connection), distance: 42_195, strokeRate: nil, level: 24,
                                             target: .distance(meters: 50_000), progress: 0.84, remaining: 7_805),
                           connectionLost: true)),
        ]
        return models.flatMap { id, name, model in [
            GalleryState(id: "live.landscape\(id)", screen: "Live", name: "landscape, \(name)", isLiveScreen: true) {
                AnyView(LiveView(model: model))
            },
            GalleryState(id: "live.landscapeSE\(id)", screen: "Live", name: "landscape 667 x 375, \(name)",
                         isLiveScreen: true) {
                AnyView(LiveView(model: model).frame(width: 667, height: 375))
            },
        ] } + [
            // Short, narrow window (Mac): rails with the small metrics below the main value.
            GalleryState(id: "live.rails520x480", screen: "Live", name: "rails 520 x 480, intervals", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork)))
                    .frame(width: 520, height: 480))
            },
        ]
    }

    @MainActor private static var liveStates: [GalleryState] {
        func live(_ id: String, _ name: String, _ model: LiveModel) -> GalleryState {
            GalleryState(id: "live.\(id)", screen: "Live", name: name, isLiveScreen: true) {
                AnyView(LiveView(model: model))
            }
        }
        func summary(_ id: String, _ name: String, _ summary: WorkoutSummary, mode: SummaryMode = .normal,
                     storeUnavailable: Bool = false, samples: [WorkoutSample] = [],
                     zones: HeartRateZones? = nil, width: CGFloat? = nil, ghostResult: GhostResult? = nil,
                     isNewPersonalBest: Bool = false, cooldownSamples: [WorkoutSample] = [],
                     calorieSource: CalorieSource = .console) -> GalleryState {
            GalleryState(id: "summary.\(id)", screen: "Summary", name: name, isLiveScreen: false) {
                let view = SummaryView(summary: summary, samples: samples, cooldownSamples: cooldownSamples, mode: mode, zones: zones, storeUnavailable: storeUnavailable,
                                       ghostResult: ghostResult, isNewPersonalBest: isNewPersonalBest)
                    .environment(\.calorieSource, calorieSource)
                if let width { return AnyView(view.frame(width: width, height: 640)) }
                return AnyView(view)
            }
        }
        let range = Fixtures.live(Fixtures.snapshot()).levelRange
        var states: [GalleryState] = []
        states += [
            summary("justRow", "with charts and splits", Fixtures.detail().summary, samples: Fixtures.detail().samples),
            summary("zones", "time in zones", Fixtures.detail().summary, samples: Fixtures.detail().samples,
                    zones: Fixtures.zones),
            summary("intervals", "intervals, work-phase table", Fixtures.intervalDetail().summary,
                    samples: Fixtures.intervalDetail().samples),
            summary("program", "program, profile and level chart", Fixtures.programDetail().summary,
                    samples: Fixtures.programDetail().samples),
            summary("cooldown", "with a cooldown", Fixtures.summaryWithCooldown(), samples: Fixtures.detail().samples,
                    cooldownSamples: Fixtures.cooldownSamples()),
            summary("cooldownNoHR", "with a cooldown, no heart rate", Fixtures.summaryWithCooldown(),
                    samples: Fixtures.detail().samples, cooldownSamples: Fixtures.cooldownSamples(heartRate: false)),
            summary("noSamples", "without samples", Fixtures.summary()),
            summary("calorieEstimate", "calorie target on the estimate, with note", Fixtures.calorieSummary(estimate: true),
                    calorieSource: .estimate),
            summary("calorieNoEstimate", "estimate chosen, none stored for this workout",
                    Fixtures.calorieSummary(estimate: false, source: nil), calorieSource: .estimate),
            summary("cooldownCalorieEstimate", "calorie estimate with a cooldown section",
                    Fixtures.calorieSummary(estimate: true, cooldown: true), samples: Fixtures.detail().samples,
                    cooldownSamples: Fixtures.cooldownSamples(), calorieSource: .estimate),
            summary("calorieEstimate320", "calorie estimate, compact 320 pt", Fixtures.calorieSummary(estimate: true, cooldown: true),
                    width: 320, cooldownSamples: Fixtures.cooldownSamples(), calorieSource: .estimate),
            summary("targetReached", "target reached", Fixtures.summary(target: .distance(meters: 6_000), reached: true)),
            summary("noHeartRate", "no heart rate", Fixtures.detail(heartRate: false).summary,
                    samples: Fixtures.detail(heartRate: false).samples),
            summary("recovered", "recovered", Fixtures.summary(), mode: .recovered),
            summary("demo", "demo", Fixtures.summary(), mode: .demo),
            summary("ghostBeaten", "ghost beaten (seconds)",
                    Fixtures.summary(target: .distance(meters: 2_000), reached: true), ghostResult: .beaten(by: .seconds(4.3))),
            summary("ghostBehind", "ghost ahead (metres)",
                    Fixtures.summary(target: .time(seconds: 1_800), reached: true), ghostResult: .behind(by: .meters(24))),
            summary("ghostNotFinished", "ghost, target not reached",
                    Fixtures.summary(target: .distance(meters: 2_000)), ghostResult: .notFinished),
            summary("newPersonalBest", "new personal best, ghost beaten",
                    Fixtures.summary(target: .distance(meters: 2_000), reached: true),
                    ghostResult: .beaten(by: .seconds(4.3)), isNewPersonalBest: true),
            summary("storeUnavailable", "store unavailable", Fixtures.summary(), storeUnavailable: true),
            summary("extremeValues", "extreme values", Fixtures.extremeSummary()),
            summary("compact320", "compact 320 pt, recovered", Fixtures.extremeSummary(), mode: .recovered, width: 320),
            summary("twoColumn", "at the switch width: two columns", Fixtures.detail().summary,
                    samples: Fixtures.detail().samples, width: SummaryLayout.switchWidth(large: true)),
            summary("belowSwitch", "1 pt below the switch width: one column", Fixtures.detail().summary,
                    samples: Fixtures.detail().samples, width: SummaryLayout.switchWidth(large: true) - 1),
            live("ready", "ready", Fixtures.live(Fixtures.snapshot(phase: .ready, elapsed: .zero, distance: 0, strokes: 0, calories: 0, strokeRate: nil, heartRate: nil, pace: nil))),
            live("running", "running", Fixtures.live(Fixtures.snapshot())),
            live("runningTarget", "running, target 2,000 m (40 %)",
                 Fixtures.live(Fixtures.snapshot(distance: 800, target: .distance(meters: 2_000), progress: 0.4, remaining: 1_200))),
            live("paused", "paused", Fixtures.live(Fixtures.snapshot(phase: .paused(.user), strokeRate: nil, pace: nil))),
            live("autoPaused", "auto-paused", Fixtures.live(Fixtures.snapshot(phase: .paused(.auto), strokeRate: nil, pace: nil))),
            live("consolePaused", "paused at the console", Fixtures.live(Fixtures.snapshot(phase: .paused(.console), strokeRate: nil, pace: nil))),
            live("connectionLost", "connection lost", Fixtures.live(Fixtures.snapshot(phase: .paused(.connection), strokeRate: nil, pace: nil), connectionLost: true)),
            live("paceUnavailable", "pace unavailable", Fixtures.live(Fixtures.snapshot(pace: nil))),
            live("manual", "manual rower", Fixtures.live(Fixtures.snapshot(), kind: .manual)),
            live("demo", "demo", Fixtures.live(Fixtures.snapshot(), isDemo: true)),
            GalleryState(id: "live.targetReached", screen: "Live", name: "target reached, 2,000 m", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownOffer()))
            },
            GalleryState(id: "live.workoutComplete", screen: "Live", name: "workout complete (intervals)", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownOffer(target: .intervals(Fixtures.timedIntervals))))
            },
            GalleryState(id: "live.targetReachedTime", screen: "Live", name: "target reached, time target (distance as hero)", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownOffer(target: .time(seconds: 600))))
            },
            GalleryState(id: "live.targetReachedManual", screen: "Live", name: "target reached, manual rower (no level row)", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownOffer(kind: .manual)))
            },
            GalleryState(id: "live.targetReachedCompact", screen: "Live", name: "target reached, compact 320 x 480", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownOffer()).frame(width: 320, height: 480))
            },
            GalleryState(id: "live.cooldownWaiting", screen: "Live", name: "cooldown, waiting for the first stroke", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownActive(waiting: true)))
            },
            GalleryState(id: "live.cooldown", screen: "Live", name: "cooldown, running", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownActive()))
            },
            GalleryState(id: "live.cooldownManual", screen: "Live", name: "cooldown, manual rower", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownActive(kind: .manual)))
            },
            GalleryState(id: "live.cooldownCompact", screen: "Live", name: "cooldown, compact 320 x 480", isLiveScreen: true) {
                AnyView(CooldownView(model: Fixtures.cooldownActive()).frame(width: 320, height: 480))
            },
            live("levelMin", "level 1 (minimum)", Fixtures.live(Fixtures.snapshot(level: range.lowerBound))),
            live("levelMax", "level 24 (maximum)", Fixtures.live(Fixtures.snapshot(level: range.upperBound))),
            live("extremeValues", "extreme values",
                 Fixtures.live(Fixtures.snapshot(elapsed: .seconds(2 * 3600 + 15 * 60 + 30), distance: 42_195, strokes: 15_000,
                                 calories: 3_000, strokeRate: 45, heartRate: 199))),
            live("targetTime", "target 30 min",
                 Fixtures.live(Fixtures.snapshot(target: .time(seconds: 1_800), progress: 754.0 / 1_800, remaining: 1_046))),
            live("targetCalories", "target 300 kcal",
                 Fixtures.live(Fixtures.snapshot(target: .calories(300), progress: 96.0 / 300, remaining: 204))),
            live("targetStrokes", "target 1,000 strokes",
                 Fixtures.live(Fixtures.snapshot(target: .strokes(1_000), progress: 0.312, remaining: 688))),
            live("hrZone1", "heart rate zone 1, strap",
                 Fixtures.live(Fixtures.snapshot(heartRate: 100), heartRateZone: 1, heartRateSource: .strap)),
            live("hrZone3Strap", "heart rate zone 3, strap",
                 Fixtures.live(Fixtures.snapshot(heartRate: 140), heartRateZone: 3, heartRateSource: .strap)),
            live("hrNoZoneRower", "heart rate without zone, from the rower",
                 Fixtures.live(Fixtures.snapshot(heartRate: 88), heartRateSource: .rower)),
            live("hrHeroZone5", "heart rate as hero, zone 5",
                 Fixtures.live(Fixtures.snapshot(heartRate: 178), hero: .heartRate, heartRateZone: 5, heartRateSource: .strap)),
            live("intervalWork", "intervals, work 3/8",
                 Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork))),
            live("intervalRestCountdown", "intervals, rest countdown",
                 Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalRestCountdown, level: 4))),
            live("intervalLastWork", "intervals, last work phase (next: finish)",
                 Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalLastWork))),
            live("program", "program, segment 10/20 (− at bound)",
                 Fixtures.live(Fixtures.programSnapshot(Fixtures.programStatus))),
            live("programLastSegment", "program, last segment at maximum offset (+ disabled)",
                 Fixtures.live(Fixtures.programSnapshot(Fixtures.programLastSegment))),
            GalleryState(id: "live.compact320interval", screen: "Live", name: "compact 320 x 480, intervals", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork)))
                    .frame(width: 320, height: 480))
            },
            GalleryState(id: "live.compact320program", screen: "Live", name: "compact 320 x 480, program", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.programSnapshot(Fixtures.programStatus)))
                    .frame(width: 320, height: 480))
            },
            // iPad 6 landscape Split View, half width (S06 C2 K6: must fit without scrolling).
            GalleryState(id: "live.medium507interval", screen: "Live", name: "medium 507 x 748, intervals", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalRestCountdown, level: 4),
                                                      heartRateZone: 3, heartRateSource: .strap))
                    .frame(width: 507, height: 748))
            },
            GalleryState(id: "live.medium507program", screen: "Live", name: "medium 507 x 748, program", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.programSnapshot(Fixtures.programStatus),
                                                      heartRateZone: 3, heartRateSource: .strap))
                    .frame(width: 507, height: 748))
            },
            GalleryState(id: "live.medium507target", screen: "Live", name: "medium 507 x 748, target 2,000 m", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(
                    Fixtures.snapshot(distance: 800, target: .distance(meters: 2_000), progress: 0.4, remaining: 1_200),
                    heartRateZone: 3, heartRateSource: .strap))
                    .frame(width: 507, height: 748))
            },
            GalleryState(id: "live.ghostAhead", screen: "Live", name: "ghost, ahead", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.ghostLive(lead: 12, own: 0.42, ghost: 0.4)))
            },
            GalleryState(id: "live.ghostBehind", screen: "Live", name: "ghost, behind", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.ghostLive(lead: -8, own: 0.4, ghost: 0.42)))
            },
            GalleryState(id: "live.ghostLevel", screen: "Live", name: "ghost, level", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.ghostLive(lead: 0, own: 0.4, ghost: 0.4)))
            },
            GalleryState(id: "live.ghostCompact", screen: "Live", name: "ghost, compact 320 x 480", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.ghostLive(lead: -8, own: 0.4, ghost: 0.42)).frame(width: 320, height: 480))
            },
            GalleryState(id: "live.raceLocked", screen: "Live", name: "race against a saved workout, level locked",
                         isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.raceLockedLive()))
            },
            GalleryState(id: "live.raceLockedCompact", screen: "Live",
                         name: "race against a saved workout, level locked, compact 320 x 480", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.raceLockedLive()).frame(width: 320, height: 480))
            },
            GalleryState(id: "live.targetCompact", screen: "Live", name: "target, compact 320 x 480", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.ghostSnapshot(own: 0.62))).frame(width: 320, height: 480))
            },
            GalleryState(id: "live.compact320hrZone", screen: "Live", name: "compact 320 x 480, heart rate zone", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.snapshot(heartRate: 140), heartRateZone: 3, heartRateSource: .strap))
                    .frame(width: 320, height: 480))
            },
            GalleryState(id: "live.compact320x480", screen: "Live", name: "compact 320 x 480, target + banner", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(
                    Fixtures.snapshot(phase: .paused(.connection), distance: 42_195, strokeRate: nil, level: range.upperBound,
                                      target: .distance(meters: 50_000), progress: 0.84, remaining: 7_805),
                    connectionLost: true))
                    .frame(width: 320, height: 480))
            },
            GalleryState(id: "live.compact320x480Paused", screen: "Live", name: "compact 320 x 480, paused", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.snapshot(phase: .paused(.user), strokeRate: nil, pace: nil)))
                    .frame(width: 320, height: 480))
            },
            GalleryState(id: "live.compact320x480Ready", screen: "Live", name: "compact 320 x 480, ready", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(
                    Fixtures.snapshot(phase: .ready, elapsed: .zero, distance: 0, strokes: 0, calories: 0,
                                      strokeRate: nil, heartRate: nil, pace: nil)))
                    .frame(width: 320, height: 480))
            },
            GalleryState(id: "live.compact320x700", screen: "Live", name: "compact 320 x 700, level 24", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.snapshot(level: range.upperBound)))
                    .frame(width: 320, height: 700))
            },
            // iPhone SE portrait (375 x 667 less the status bar): the 15 mm rowing controls (S09 C9).
            GalleryState(id: "live.compactSE", screen: "Live", name: "compact 375 x 647 (iPhone SE), target", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(
                    Fixtures.snapshot(distance: 800, target: .distance(meters: 2_000), progress: 0.4, remaining: 1_200)))
                    .frame(width: 375, height: 647))
            },
            GalleryState(id: "live.compactSEInterval", screen: "Live", name: "compact 375 x 647 (iPhone SE), intervals, connection lost",
                         isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork), connectionLost: true))
                    .frame(width: 375, height: 647))
            },
            GalleryState(id: "live.compactManual", screen: "Live", name: "compact, manual rower", isLiveScreen: true) {
                AnyView(LiveView(model: Fixtures.live(Fixtures.snapshot(), kind: .manual))
                    .frame(width: 390, height: 700))
            },
        ] + landscapeStates + [
            GalleryState(id: "liveDisplay.landscape", screen: "Live display settings",
                         name: "landscape layout (main value + 2 slots)", isLiveScreen: false) {
                AnyView(LiveDisplaySettingsView(
                    hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: true,
                    compactSlotCount: 2))
            },
            GalleryState(id: "liveDisplay.full", screen: "Live display settings", name: "full layout (main value only)", isLiveScreen: false) {
                AnyView(LiveDisplaySettingsView(
                    hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false))
            },
            GalleryState(id: "liveDisplay.compact", screen: "Live display settings", name: "compact layout (main value + 3 slots)", isLiveScreen: false) {
                AnyView(LiveDisplaySettingsView(
                    hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: true))
            },
            GalleryState(id: "liveDisplay.compactSlots", screen: "Live display settings",
                         name: "compact layout, used metrics disabled", isLiveScreen: false) {
                AnyView(LiveDisplaySettingsView(
                    hero: .pace, compactSecondary: [.time, .distance, .heartRate], showsCompactSlots: true))
            },
        ] + pipDisplayStates
        return states
    }

    /// The PiP section exists only on iOS (UC-29 AC6): no PiP states on the Mac.
    private static var pipDisplayStates: [GalleryState] {
        #if os(macOS)
        return []
        #else
        let slots: [LiveMetric] = [.time, .pace, .heartRate]
        let rows: [(String, String, Bool, Bool, Bool, PiPLayoutVariant)] = [
            ("displayPiP", "PiP off", false, true, false, .regular),
            ("displayPiPActive", "PiP on", true, true, false, .regular),
            ("displayPiPFailed", "PiP start failed", false, true, true, .regular),
            ("displayPiPUnavailable", "PiP not available", false, false, false, .regular),
            ("displayPiPPhone", "PiP off, iPhone (slot 3 compact only)", false, true, false, .phone),
        ]
        return rows.map { id, name, active, possible, failed, variant in
            GalleryState(id: "live.\(id)", screen: "Live display settings", name: "Picture in Picture: \(name)",
                         isLiveScreen: false) {
                AnyView(LiveDisplaySettingsView(
                    hero: .distance, compactSecondary: slots, showsCompactSlots: false, pipSupported: true,
                    pipActive: active, pipPossible: possible, pipStartFailed: failed, pipVariant: variant))
            }
        } + [
            GalleryState(id: "live.displayPiPWide", screen: "Live display settings",
                         name: "Picture in Picture: iPad, format wide", isLiveScreen: false) {
                AnyView(LiveDisplaySettingsView(
                    hero: .distance, compactSecondary: slots, showsCompactSlots: false, pipSupported: true,
                    pipPossible: true, pipVariant: .wide, pipFormatOffered: true, pipFormat: .wide))
            },
        ]
        #endif
    }
}
#endif
