import RowerKit
import SwiftUI

/// Settings as presented from `RootView` (UC-32 AC1): sheet chrome (own navigation stack, title,
/// Done) around the overview and its pages, built by `SettingsPages`.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismissSheet
    @State private var path: [SettingsRoute] = []
    /// The page pushed once the stack is on screen (tip note: support; Debug `-settingsRoute`).
    private let initialRoute: SettingsRoute?
    @State private var initialRouteApplied = false

    #if DEBUG
    let openDeveloper: (DeveloperRoute) -> Void

    /// `initialRoute` opens that page at once (the tip note opens the support page).
    init(initialRoute: SettingsRoute? = nil, openDeveloper: @escaping (DeveloperRoute) -> Void) {
        self.initialRoute = initialRoute
        self.openDeveloper = openDeveloper
    }
    #else
    init(initialRoute: SettingsRoute? = nil) {
        self.initialRoute = initialRoute
    }
    #endif

    var body: some View {
        #if DEBUG
        SettingsPages(openDeveloper: openDeveloper) { content($0) }
        #else
        SettingsPages { content($0) }
        #endif
    }

    private func content(_ pages: SettingsPageBuilder) -> some View {
        NavigationStack(path: $path) {
            pages.overview
                .navigationTitle(Text("Settings"))
                #if os(iOS)
                // Plan review S2 fallback: the overview (≈ 773 pt in the gallery snapshot) does not
                // fit under a large title in the iPhone sheet.
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .navigationDestination(for: SettingsRoute.self) { pages.page($0) }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        // Not while deleting: the wipe dismisses Settings itself when it is done.
                        Button("Done") { dismissSheet() }
                            .disabled(pages.deletingAllData != nil)
                    }
                }
        }
        .interactiveDismissDisabled(pages.deletingAllData != nil)
        .task {
            // Pushed after the stack appeared, without animation: an initial path given while the
            // sheet is presented at launch was dropped and the overview showed (S11b verify).
            guard let initialRoute, !initialRouteApplied else { return }
            initialRouteApplied = true
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { path = [initialRoute] }
        }
    }

    /// The data wipe behind the delete actions. `defaults` and `domain` are injected so tests
    /// never touch the standard defaults. The store is wiped first; when that throws, no defaults
    /// are touched. Afterwards the onboarding flag is set to `false` explicitly on the same
    /// instance, so `RootView` shows onboarding at once. `health` goes off without reading the
    /// defaults (UC-24 AC2); Health data itself stays. `wipeStore` replaces the store wipe in tests.
    ///
    /// iCloud (S10 F3): `.allDevices` keeps sync on. The mirror pauses, the synced settings are
    /// removed from iCloud (with the reset marker the other devices apply), the store deletes every
    /// object while it still syncs (the deletions are exported, later when offline), the local
    /// defaults are wiped except the consent, and the mirror runs again. `.resetThisDevice` and
    /// `.deleteAll` stop the mirror and turn sync off first, then replace the store files with a
    /// fresh local store (`WorkoutStore.wipeLocally`, S10 F5) and wipe this device; iCloud and the
    /// other devices keep their data. The tip flag always survives.
    static func deleteAllData(_ kind: DataDeletion = .deleteAll, store: WorkoutStore,
                              deviceManager: DeviceManager, defaults: UserDefaults, domain: String?,
                              health: HealthSync? = nil, cloud: CloudSync? = nil,
                              wipeStore: (() async throws -> Void)? = nil) async throws {
        if let cloud {
            if kind.isLocal {
                await cloud.stopSyncForDeletion()
                // Sync is off from here on, also when the local wipe below fails (S10 review L3).
                cloud.resetAfterWipe()
            } else {
                cloud.beginDeletionOnAllDevices()
            }
        }
        // Sync stays on: the mirror runs again also when the wipe fails.
        defer { if !kind.isLocal { cloud?.endDeletionOnAllDevices() } }
        let kept = DataDeletionRules.keptKeys(kind).compactMap { key in defaults.object(forKey: key).map { (key, $0) } }
        if let wipeStore {
            try await wipeStore()
        } else if kind.isLocal {
            // Never delete objects in a file that may sync again (S10 F5): new store files.
            try await store.wipeLocally()
        } else {
            try await store.deleteAll()
        }
        deviceManager.forgetAllDevices()
        if let domain {
            // Key by key first: `removePersistentDomain` alone does not notify `@AppStorage`, so
            // views that stay alive (RootView's weekly goal keys) would keep their old values.
            for key in (defaults.persistentDomain(forName: domain) ?? [:]).keys {
                defaults.removeObject(forKey: key)
            }
            defaults.removePersistentDomain(forName: domain)
        }
        defaults.set(false, forKey: ProfileKeys.onboardingCompleted)
        // The own unsaved set stays present (empty): without the key the next launch would adopt
        // unsaved workouts synced from other devices as this device's own (S10 Decision 8).
        defaults.set([String](), forKey: RecoveryRules.ownIDsKey)
        for (key, value) in kept { defaults.set(value, forKey: key) }
        if kind.isLocal {
            defaults.removeObject(forKey: CloudSyncKeys.syncEnabled)
            defaults.removeObject(forKey: CloudSyncKeys.consentDate)
        }
        health?.reset()
        deviceManager.bluetoothAllowed = false
    }

    /// Delete all data is disabled while a session is active (UC-24 AC1).
    nonisolated static func canDeleteAllData(sessionActive: Bool) -> Bool { !sessionActive }

}

#if DEBUG
#Preview("Profile: sex menu, 320 pt") {
    Form { ProfileSexRow(sex: .notSpecified) { _ in } }
        .frame(width: 320, height: 200)
}

#Preview("Settings sheet (developer rows)") {
    SettingsView { _ in }
        .environment(DeviceManager())
        .environment(WorkoutStore(inMemory: true))
}
#endif
