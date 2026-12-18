import RowerKit

/// What a tap on the PiP window's play/pause button does (UC-29 AC3, S11 Decision 14).
enum PiPAction: Equatable {
    case pause
    case resume
}

/// Pure rules of the Picture in Picture controller (S11 Decisions 11, 14, 15). No AVKit, so they
/// are unit tested on every platform.
enum PiPPlayback {
    /// `setPlaying(false)` pauses a running workout (a user pause, UC-08), `setPlaying(true)`
    /// resumes a paused one (any reason). Taps at "Target reached", during the cooldown, before the
    /// first stroke and after the end do nothing.
    static func action(setPlaying playing: Bool, phase: SessionPhase?, cooldown: Bool) -> PiPAction? {
        guard !cooldown, let phase else { return nil }
        switch phase {
        case .running: return playing ? nil : .pause
        case .paused: return playing ? .resume : nil
        case .ready, .ended: return nil
        }
    }

    /// The PiP button shows "play" exactly while the workout is paused; never at "Target reached"
    /// or during the cooldown.
    static func isPaused(phase: SessionPhase?, cooldown: Bool) -> Bool {
        guard !cooldown, case .paused = phase else { return false }
        return true
    }

    /// "During a session" (Decision 11): the live screen, "Target reached" or the cooldown is shown,
    /// not the summary.
    static func liveShown(hasEngine: Bool, hasCooldown: Bool, hasSummary: Bool) -> Bool {
        (hasEngine || hasCooldown) && !hasSummary
    }

    /// Frames are rendered only on the live screen while PiP is active, or possible with the
    /// automatic start armed (Decision 11).
    static func rendersFrames(liveShown: Bool, active: Bool, possible: Bool, autoStart: Bool) -> Bool {
        liveShown && (active || (possible && autoStart))
    }

    /// The automatic start when leaving the app (UC-29 AC4, Decision 15).
    static func startsAutomatically(autoStart: Bool, liveShown: Bool) -> Bool {
        autoStart && liveShown
    }

    /// `live.pipAutoStart`, per device, default on (Decision 17).
    static let autoStartKey = "live.pipAutoStart"

    static func autoStart(stored: Bool?) -> Bool { stored ?? true }
}
