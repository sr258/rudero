import Foundation
import Testing
@testable import Rower

/// Onboarding rules extracted from the views (S06c Decision 13).
struct OnboardingRulesTests {
    @Test func healthStepOnlyWhereAvailable() {
        #expect(OnboardingRules.showsHealthStep(isAvailable: true))
        #expect(!OnboardingRules.showsHealthStep(isAvailable: false))
    }

    @Test func bluetoothStartsAfterOnboardingUnlessDeferred() {
        #expect(OnboardingRules.startsBluetooth(onboardingCompleted: true, deferred: false))
        #expect(!OnboardingRules.startsBluetooth(onboardingCompleted: true, deferred: true))
        #expect(!OnboardingRules.startsBluetooth(onboardingCompleted: false, deferred: false))
        #expect(!OnboardingRules.startsBluetooth(onboardingCompleted: false, deferred: true))
    }

    @MainActor @Test func deferredLineOnlyOutsideDemoMode() {
        #expect(HomeModel.showsBluetoothDeferred(bluetoothAllowed: false, isDemo: false))
        #expect(!HomeModel.showsBluetoothDeferred(bluetoothAllowed: false, isDemo: true))
        #expect(!HomeModel.showsBluetoothDeferred(bluetoothAllowed: true, isDemo: false))
    }

    @Test func bluetoothStepWaitsForTheDialog() {
        // Still undetermined, the dialog is up (app inactive): keep waiting however long it takes.
        #expect(!OnboardingRules.bluetoothStepFinished(isUndetermined: true, polls: 500, wasInactive: true))
        // Answered: continue at once.
        #expect(OnboardingRules.bluetoothStepFinished(isUndetermined: false, polls: 0, wasInactive: true))
        // No dialog ever showed: continue after the grace period only.
        #expect(!OnboardingRules.bluetoothStepFinished(isUndetermined: true, polls: 3, wasInactive: false))
        #expect(OnboardingRules.bluetoothStepFinished(isUndetermined: true,
                                                      polls: OnboardingRules.bluetoothGracePolls, wasInactive: false))
    }
}
