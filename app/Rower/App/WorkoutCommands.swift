import RowerKit
import SwiftUI

/// What the Space key does on the live screen (NFR-08).
enum SpaceAction: Equatable { case pause, resume }

/// Rules of the Workout menu (S11 Decision 2); pure so they are unit-tested.
@MainActor enum WorkoutShortcuts {
    /// Pause while running, Resume while paused (any reason); nothing on Ready, after the end,
    /// during the target offer or cooldown, without the live screen or while "End session?" asks.
    static func space(phase: SessionPhase?, cooldown: LiveCooldown?, liveShown: Bool) -> SpaceAction? {
        guard liveShown, cooldown == nil, let phase else { return nil }
        switch phase {
        case .running: return .pause
        case .paused: return .resume
        case .ready, .ended: return nil
        }
    }

    /// Level Up / Down: enabled exactly when the live screen's own − / + buttons are.
    static func canChangeLevel(by delta: Int, snapshot: SessionSnapshot?, cooldown: LiveCooldown?,
                               kind: RowerKind, levelRange: ClosedRange<Int>, liveShown: Bool) -> Bool {
        guard liveShown, let snapshot else { return false }
        if case .ended = snapshot.phase { return false }
        return LiveModel.canChangeLevel(by: delta, snapshot: snapshot, cooldown: cooldown,
                                        kind: kind, levelRange: levelRange)
    }
}

/// The live screen's current menu state and actions, published with `focusedSceneValue` so the
/// menu updates with the session (a `Commands` body does not observe it reliably).
/// Equality compares only the flags the menu shows: the closures decide at call time and capture
/// only references, so SwiftUI may keep the first ones and the menu is not rebuilt every second.
struct WorkoutMenuState: Equatable {
    static func == (a: WorkoutMenuState, b: WorkoutMenuState) -> Bool {
        a.space == b.space && a.canLevelUp == b.canLevelUp && a.canLevelDown == b.canLevelDown
    }

    var space: SpaceAction?
    var canLevelUp = false
    var canLevelDown = false
    var togglePause: () -> Void = {}
    var levelUp: () -> Void = {}
    var levelDown: () -> Void = {}
}

private struct WorkoutMenuStateKey: FocusedValueKey { typealias Value = WorkoutMenuState }

extension FocusedValues {
    var workoutMenu: WorkoutMenuState? {
        get { self[WorkoutMenuStateKey.self] }
        set { self[WorkoutMenuStateKey.self] = newValue }
    }
}

struct WorkoutCommands: Commands {
    @FocusedValue(\.workoutMenu) private var menu

    var body: some Commands {
        CommandMenu("Workout") {
            Button(menu?.space == .resume ? "Resume" : "Pause") { menu?.togglePause() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(menu?.space == nil)
            Button("Level Up") { menu?.levelUp() }
                .keyboardShortcut(.upArrow, modifiers: [])
                .disabled(menu?.canLevelUp != true)
            Button("Level Down") { menu?.levelDown() }
                .keyboardShortcut(.downArrow, modifiers: [])
                .disabled(menu?.canLevelDown != true)
        }
        #if os(macOS)
        CommandGroup(after: .windowArrangement) { KeepOnTopToggle() }
        #endif
    }
}
