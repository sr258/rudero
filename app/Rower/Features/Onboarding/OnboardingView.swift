import RowerKit
import SwiftUI

/// One onboarding screen as a whole composition (NFR-21): content and actions form one centred block
/// while it fits (no empty band between text and buttons, S09 review); otherwise the content scrolls
/// and the actions sit in a bar below it, or (iPhone landscape) in a column beside it.
struct OnboardingPage<Content: View, Actions: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var sideBySide: Bool { verticalSizeClass == .compact }
    #else
    private var sideBySide: Bool { false }
    #endif
    private var centredBlock: Bool { !sideBySide }

    var body: some View {
        if centredBlock {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 40) {
                    VStack(spacing: 20) { content }
                        .multilineTextAlignment(.center)
                    VStack(spacing: 20) { actions }
                }
                .padding()
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar
            }
        } else if sideBySide {
            HStack(spacing: 20) {
                scrolling
                VStack(spacing: 20) { actions }
                    .frame(width: 260)
                    .padding(.trailing)
            }
        } else {
            bottomBar
        }
    }

    /// The content scrolls, the actions sit in a bar below it.
    private var bottomBar: some View {
        scrolling
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 20) { actions }
                    .padding()
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                    .background(.bar)
            }
    }

    private var scrolling: some View {
        ScrollView {
            VStack(spacing: 20) { content }
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
        }
    }
}

/// The primary action of an onboarding screen: at least 77 pt high (NFR-22).
struct OnboardingPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 77)
            .foregroundStyle(.white)
            .background(Color.accentColor.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Secondary onboarding actions ("Skip", "Later", "Not now"): 44 pt tap target.
struct OnboardingSecondaryButtonStyle: ButtonStyle {
    var minHeight: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .foregroundStyle(Color.accentColor)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Screen 1: welcome (UC-21 AC3).
struct OnboardingWelcomeView: View {
    var onContinue: () -> Void = {}
    var onSkip: () -> Void = {}

    var body: some View {
        OnboardingPage {
            Image(systemName: "figure.rower")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Rudero")
                .font(.largeTitle.bold())
            Text("Train on your SportPlus Cardiofit rowing machine: live values, workouts and your history.")
        } actions: {
            Button(action: onContinue) { Text("Continue") }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .accessibilityIdentifier("onboarding.continue")
            Button(action: onSkip) { Text("Skip") }
                .buttonStyle(OnboardingSecondaryButtonStyle())
                .accessibilityIdentifier("onboarding.skip")
        }
    }
}

/// Screen 2: Bluetooth. "Allow Bluetooth" starts Bluetooth so the system dialog appears on this screen;
/// "Later" skips it (UC-21 AC3).
struct OnboardingBluetoothView: View {
    /// True while the system dialog is up; both buttons are disabled then.
    var isBusy = false
    var onAllow: () -> Void = {}
    var onLater: () -> Void = {}

    var body: some View {
        OnboardingPage {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Connect to your rower")
                .font(.largeTitle.bold())
            Text("The app finds your rower and your heart rate strap via Bluetooth. Your device asks for permission next. Without it you can still try the demo.")
        } actions: {
            Button(action: onAllow) { Text("Allow Bluetooth") }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .disabled(isBusy)
                .accessibilityIdentifier("onboarding.bluetoothAllow")
            Button(action: onLater) { Text("Later") }
                .buttonStyle(OnboardingSecondaryButtonStyle())
                .disabled(isBusy)
                .accessibilityIdentifier("onboarding.bluetoothLater")
        }
    }
}

/// Screen 3: the profile form with Done and Skip as its last section (I-15). They scroll with the
/// form instead of sitting pinned, so dismissing the keyboard cannot hit them by accident; dragging the
/// form closes the keyboard.
struct OnboardingProfileView: View {
    var profile: Profile
    var weightUnit: WeightUnit
    var year: Int = CurrentYear.value
    var onChange: (Profile) -> Void = { _ in }
    var onChangeUnit: (WeightUnit) -> Void = { _ in }
    var onDone: () -> Void = {}
    var onSkip: () -> Void = {}

    private var form: some View {
        Form {
            ProfileForm(profile: profile, weightUnit: weightUnit, year: year,
                        onChange: onChange, onChangeUnit: onChangeUnit, keyboardCloseButton: false,
                        footerNote: "You can change everything later in Settings.",
                        showsCalorieNote: true)
            Section {
                // NFR-22: 77 pt buttons, 20 pt apart.
                VStack(spacing: 20) {
                    Button(action: onDone) { Text("Done") }
                        .buttonStyle(OnboardingPrimaryButtonStyle())
                        .accessibilityIdentifier("onboarding.done")
                    Button(action: onSkip) { Text("Skip") }
                        .buttonStyle(OnboardingSecondaryButtonStyle(minHeight: 77))
                        .accessibilityIdentifier("onboarding.profileSkip")
                }
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
        }
        .formStyle(.grouped)
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    var body: some View {
        // Readable width on a wide iPad or Mac window.
        form
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .navigationTitle(Text("Your profile"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}

/// Pure onboarding rules (S06c Decision 13); unit-tested in `RowerTests`.
enum OnboardingRules {
    /// The Apple Health screen follows the profile screen only where Health exists (UC-21 AC3, UC-22 AC3).
    static func showsHealthStep(isAvailable: Bool) -> Bool { isAvailable }

    /// Bluetooth starts once onboarding is completed, unless the user chose "Later" or skipped the
    /// Bluetooth step: then it waits for "Allow Bluetooth" on Home, so the system dialog never shows up
    /// unasked (UC-21 AC3).
    static func startsBluetooth(onboardingCompleted: Bool, deferred: Bool) -> Bool {
        onboardingCompleted && !deferred
    }

    static func startsBluetooth(defaults: UserDefaults) -> Bool {
        startsBluetooth(onboardingCompleted: defaults.bool(forKey: ProfileKeys.onboardingCompleted),
                        deferred: defaults.bool(forKey: ProfileKeys.bluetoothDeferred))
    }

    /// Polls between the check for an answered Bluetooth dialog; after this many without the dialog
    /// ever showing (the app never became inactive: already answered, no Bluetooth), the flow moves on.
    static let bluetoothGracePolls = 10

    /// The profile follows once the Bluetooth permission is answered, or when no dialog showed up
    /// within the grace period. While the dialog is up the app is inactive, so the flow keeps waiting.
    static func bluetoothStepFinished(isUndetermined: Bool, polls: Int, wasInactive: Bool) -> Bool {
        if !isUndetermined { return true }
        return !wasInactive && polls >= bluetoothGracePolls
    }
}

/// Screen 4: Apple Health (UC-22 AC1). "Save to Apple Health" asks for permission, "Not now" skips.
struct OnboardingHealthView: View {
    /// True while the permission request runs; both buttons are disabled then.
    var isBusy = false
    /// The permission request failed: an alert explains it and the user can try again.
    var enableFailed = false
    var onDismissFailure: () -> Void = {}
    var onSave: () -> Void = {}
    var onNotNow: () -> Void = {}

    var body: some View {
        OnboardingPage {
            Image(systemName: "heart.fill")
                .font(.system(size: 64))
                .foregroundStyle(.red)
                .accessibilityHidden(true)
            Text("Apple Health")
                .font(.largeTitle.bold())
            Text("Rudero saves each workout you keep to Apple Health as indoor rowing: start, duration, active energy, heart rate and, on iOS 18 or later, distance. Rudero does not read any Health data. You can turn this off at any time; workouts already in Health stay there.")
        } actions: {
            Button(action: onSave) { Text("Save to Apple Health") }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .disabled(isBusy)
                .accessibilityIdentifier("onboarding.healthSave")
            Button(action: onNotNow) { Text("Not now") }
                .buttonStyle(OnboardingSecondaryButtonStyle())
                .disabled(isBusy)
                .accessibilityIdentifier("onboarding.healthNotNow")
        }
        .healthEnableFailedAlert(isPresented: enableFailed, onDismiss: onDismissFailure)
    }
}

/// The onboarding flow, shown by `RootView` instead of the tabs: welcome, Bluetooth, profile, then Apple
/// Health where available.
/// `onComplete` sets the flag, which brings up the tabs.
struct OnboardingFlow: View {
    @Environment(DeviceManager.self) private var deviceManager
    @Environment(HealthSync.self) private var health: HealthSync?
    var onComplete: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var showBluetooth = false
    @State private var showProfile = false
    @State private var showHealth = false
    @State private var healthBusy = false
    @State private var bluetoothBusy = false
    /// The app became inactive since "Allow Bluetooth": the system dialog is (or was) up.
    @State private var wasInactive = false
    private let stored = StoredProfile()

    var body: some View {
        NavigationStack {
            OnboardingWelcomeView(onContinue: { showBluetooth = true }, onSkip: {
                deferBluetooth()
                onComplete()
            })
                .navigationDestination(isPresented: $showBluetooth) {
                    OnboardingBluetoothView(isBusy: bluetoothBusy, onAllow: allowBluetooth,
                                            onLater: {
                                                deferBluetooth()
                                                showProfile = true
                                            })
                        .navigationBarBackButtonHidden(true)
                        .navigationDestination(isPresented: $showProfile) {
                            profileScreen
                        }
                }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .inactive { wasInactive = true }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private var profileScreen: some View {
        OnboardingProfileView(
            profile: stored.profile, weightUnit: stored.weightUnit,
            onChange: { stored.profile = $0 },
            onChangeUnit: { stored.weightUnit = $0 },
            onDone: finishProfile, onSkip: finishProfile)
            .navigationBarBackButtonHidden(true)
            .navigationDestination(isPresented: $showHealth) {
                OnboardingHealthView(
                    isBusy: healthBusy,
                    enableFailed: health?.enableFailed ?? false,
                    onDismissFailure: { health?.dismissEnableFailure() },
                    onSave: saveToHealth,
                    onNotNow: onComplete)
                    .navigationBarBackButtonHidden(true)
            }
    }

    /// Starts Bluetooth, which shows the system dialog on this screen; the profile follows once it is
    /// answered (UC-21 AC3).
    private func allowBluetooth() {
        guard !bluetoothBusy else { return }
        bluetoothBusy = true
        wasInactive = false
        UserDefaults.standard.removeObject(forKey: ProfileKeys.bluetoothDeferred)
        deviceManager.bluetoothAllowed = true
        Task {
            var polls = 0
            while !OnboardingRules.bluetoothStepFinished(
                isUndetermined: deviceManager.isBluetoothAuthorizationUndetermined, polls: polls, wasInactive: wasInactive) {
                try? await Task.sleep(for: .milliseconds(200))
                polls += 1
            }
            bluetoothBusy = false
            showProfile = true
        }
    }

    /// "Later" and Skip: completing onboarding does not start Bluetooth; Home offers it (UC-21 AC3).
    private func deferBluetooth() {
        UserDefaults.standard.set(true, forKey: ProfileKeys.bluetoothDeferred)
    }

    /// Done and Skip on the profile screen lead to Apple Health, or complete where it is unavailable.
    private func finishProfile() {
        if OnboardingRules.showsHealthStep(isAvailable: health?.isAvailable ?? false) {
            showHealth = true
        } else {
            onComplete()
        }
    }

    private func saveToHealth() {
        guard let health, !healthBusy else { return }
        healthBusy = true
        Task {
            await health.enable()
            healthBusy = false
            if !health.enableFailed { onComplete() }
        }
    }
}

#if DEBUG
#Preview("Onboarding: welcome") {
    OnboardingWelcomeView()
}

#Preview("Onboarding: Bluetooth") {
    OnboardingBluetoothView()
}

#Preview("Onboarding: Bluetooth, waiting for the dialog") {
    OnboardingBluetoothView(isBusy: true)
}

#Preview("Onboarding: Apple Health") {
    OnboardingHealthView()
}

#Preview("Onboarding: Apple Health, enable failed") {
    OnboardingHealthView(enableFailed: true)
}

#Preview("Onboarding: Apple Health, 320 pt") {
    OnboardingHealthView()
        .frame(width: 320, height: 640)
}

#Preview("Onboarding: profile") {
    NavigationStack {
        OnboardingProfileView(profile: Fixtures.profile, weightUnit: .kg, year: Fixtures.profileYear)
    }
}
#Preview("Onboarding: profile, 320 pt") {
    NavigationStack {
        OnboardingProfileView(profile: Fixtures.profile, weightUnit: .lb, year: Fixtures.profileYear)
            .frame(width: 320, height: 640)
    }
}
#endif
