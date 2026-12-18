import RowerKit
import SwiftUI

/// The live screen in the app: builds `LiveModel` from the session controller and the device,
/// stores the display choice (Decision 21) and asks before ending (Decision 25).
/// `LiveView` itself has #Previews and gallery states for every state.
struct LiveScreen: View {
    @Environment(SessionController.self) private var controller
    @Environment(DeviceManager.self) private var deviceManager
    @AppStorage("live.hero") private var heroRaw = LiveMetric.distance.rawValue
    @AppStorage("live.compactSecondary") private var compactRaw = "time,pace,heartRate"
    @State private var confirmEnd = false
    #if os(iOS)
    @Environment(PiPController.self) private var pip: PiPController?
    #endif
    private let stored = StoredProfile()

    var body: some View {
        // The PiP layer host is the first child, so its identity survives the switch between
        // `LiveView` and `CooldownView` (S11 Decision 10).
        ZStack {
            #if os(iOS)
            if let pip {
                PiPLayerHost(displayLayer: pip.layer)
                    .frame(width: 2, height: 2)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            #endif
            content
        }
        .focusedSceneValue(\.workoutMenu, menuState)
    }

    @ViewBuilder private var content: some View {
        if let snapshot = controller.snapshot, controller.cooldown != nil {
            // "Target reached" and the cooldown (UC-08 AC8).
            CooldownView(model: model(snapshot))
        } else if let snapshot = controller.snapshot {
            LiveView(model: model(snapshot))
                // An alert, not a confirmation dialog: on a regular-width iPad the dialog is a
                // popover anchored to this full-screen view, which has no room for it, so it stayed
                // invisible while dimming the screen (owner test S03).
                .alert("End session?", isPresented: $confirmEnd) {
                    Button("End", role: .destructive) { controller.end() }
                    Button("Continue rowing", role: .cancel) {}
                }
        }
    }

    private var menuState: WorkoutMenuState? {
        guard let snapshot = controller.snapshot else { return nil }
        let info = deviceManager.device.effectiveInfo
        let shown = !confirmEnd
        func can(_ delta: Int) -> Bool {
            shown && WorkoutShortcuts.canChangeLevel(
                by: delta, snapshot: snapshot, cooldown: controller.cooldown, kind: info.kind,
                levelRange: info.levelRange, liveShown: true)
        }
        let space = WorkoutShortcuts.space(phase: snapshot.phase, cooldown: controller.cooldown, liveShown: shown)
        // The closures capture only the controller (references, no view values) and decide at call
        // time: SwiftUI may keep the first closures while the flags stay equal.
        let controller = controller
        return WorkoutMenuState(
            space: space, canLevelUp: can(1), canLevelDown: can(-1),
            togglePause: {
                let now = WorkoutShortcuts.space(phase: controller.snapshot?.phase, cooldown: controller.cooldown,
                                                 liveShown: true)
                if now == .pause { controller.pause() } else if now == .resume { controller.resume() }
            },
            levelUp: { Self.changeLevel(by: 1, controller: controller) },
            levelDown: { Self.changeLevel(by: -1, controller: controller) })
    }

    private var hero: LiveMetric { Self.hero(raw: heroRaw) }

    private var compactSecondary: [LiveMetric] { Self.compactSecondary(raw: compactRaw) }

    /// The stored hero (`live.hero`); also read by the PiP controller.
    static func hero(raw: String?) -> LiveMetric { raw.flatMap(LiveMetric.init(rawValue:)) ?? .distance }

    /// The stored three compact values (`live.compactSecondary`); also read by the PiP controller.
    static func compactSecondary(raw: String?) -> [LiveMetric] {
        let stored = (raw ?? "").split(separator: ",").compactMap { LiveMetric(rawValue: String($0)) }
        return stored.count == 3 ? stored : [.time, .pace, .heartRate]
    }

    /// Zone of the live heart rate; `nil` without a heart rate or without zones (no profile).
    static func heartRateZone(heartRate: Int?, profile: Profile, year: Int) -> Int? {
        heartRate.flatMap { bpm in profile.zones(in: year)?.zone(for: bpm) }
    }

    /// − / + change the cooldown level while an offer or cooldown is shown.
    private static func changeLevel(by delta: Int, controller: SessionController) {
        if controller.cooldown != nil {
            controller.changeCooldownLevel(by: delta)
        } else {
            controller.changeLevel(by: delta)
        }
    }

    private func model(_ snapshot: SessionSnapshot) -> LiveModel {
        let device = deviceManager.device
        let info = device.effectiveInfo
        var connectionLost = true
        if case .connected = device.connection { connectionLost = false }
        return LiveModel(
            snapshot: snapshot,
            snapshotReceivedAt: controller.snapshotReceivedAt,
            connectionLost: connectionLost,
            kind: info.kind,
            levelRange: info.levelRange,
            isDemo: deviceManager.isDemo,
            heartRateZone: Self.heartRateZone(heartRate: snapshot.heartRate, profile: stored.profile,
                                              year: CurrentYear.value),
            heartRateSource: snapshot.heartRateSource,
            hero: hero,
            compactSecondary: compactSecondary,
            ghost: controller.ghostStatus,
            cooldown: controller.cooldown,
            onStart: { controller.start() },
            onPause: { controller.pause() },
            onResume: { controller.resume() },
            onEnd: { confirmEnd = true },
            onCancel: { controller.cancel() },
            onLevelDown: { Self.changeLevel(by: -1, controller: controller) },
            onLevelUp: { Self.changeLevel(by: 1, controller: controller) },
            onCoolDown: { controller.coolDown() },
            onFinish: { controller.finish() },
            onSetHero: { heroRaw = $0.rawValue },
            onSetCompactSecondary: { index, metric in
                var slots = LiveMetric.compactSlots(hero: hero, selection: compactSecondary)
                slots[index] = metric
                compactRaw = slots.map(\.rawValue).joined(separator: ",")
            })
    }
}
