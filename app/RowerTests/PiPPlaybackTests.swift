import RowerKit
import Testing
@testable import Rower

@MainActor struct PiPPlaybackTests {
    @Test func pauseButtonPausesARunningWorkout() {
        #expect(PiPPlayback.action(setPlaying: false, phase: .running, cooldown: false) == .pause)
        #expect(PiPPlayback.action(setPlaying: true, phase: .running, cooldown: false) == nil)
    }

    @Test func playButtonResumesAPausedWorkoutOfAnyReason() {
        for reason: PauseReason in [.user, .auto, .console, .connection] {
            #expect(PiPPlayback.action(setPlaying: true, phase: .paused(reason), cooldown: false) == .resume)
            #expect(PiPPlayback.action(setPlaying: false, phase: .paused(reason), cooldown: false) == nil)
        }
    }

    @Test func tapsOutsideRunningAndPausedDoNothing() {
        for playing in [true, false] {
            #expect(PiPPlayback.action(setPlaying: playing, phase: .ready, cooldown: false) == nil)
            #expect(PiPPlayback.action(setPlaying: playing, phase: .ended(.user), cooldown: false) == nil)
            #expect(PiPPlayback.action(setPlaying: playing, phase: nil, cooldown: false) == nil)
            // Target reached and the cooldown (offer or running).
            #expect(PiPPlayback.action(setPlaying: playing, phase: .running, cooldown: true) == nil)
            #expect(PiPPlayback.action(setPlaying: playing, phase: .paused(.user), cooldown: true) == nil)
        }
    }

    @Test func playbackPausedOnlyWhilePaused() {
        #expect(PiPPlayback.isPaused(phase: .paused(.user), cooldown: false))
        #expect(PiPPlayback.isPaused(phase: .paused(.auto), cooldown: false))
        #expect(!PiPPlayback.isPaused(phase: .running, cooldown: false))
        #expect(!PiPPlayback.isPaused(phase: .ready, cooldown: false))
        #expect(!PiPPlayback.isPaused(phase: nil, cooldown: false))
        #expect(!PiPPlayback.isPaused(phase: .paused(.user), cooldown: true))
    }

    @Test func liveShownRule() {
        #expect(PiPPlayback.liveShown(hasEngine: true, hasCooldown: false, hasSummary: false))
        #expect(PiPPlayback.liveShown(hasEngine: false, hasCooldown: true, hasSummary: false))
        #expect(!PiPPlayback.liveShown(hasEngine: false, hasCooldown: false, hasSummary: false))
        #expect(!PiPPlayback.liveShown(hasEngine: true, hasCooldown: false, hasSummary: true))
        #expect(!PiPPlayback.liveShown(hasEngine: false, hasCooldown: false, hasSummary: true))
    }

    @Test func framesOnlyOnTheLiveScreenWhileActiveOrArmed() {
        #expect(PiPPlayback.rendersFrames(liveShown: true, active: true, possible: false, autoStart: false))
        #expect(PiPPlayback.rendersFrames(liveShown: true, active: false, possible: true, autoStart: true))
        #expect(!PiPPlayback.rendersFrames(liveShown: true, active: false, possible: true, autoStart: false))
        #expect(!PiPPlayback.rendersFrames(liveShown: true, active: false, possible: false, autoStart: true))
        #expect(!PiPPlayback.rendersFrames(liveShown: false, active: true, possible: true, autoStart: true))
    }

    @Test func automaticStartAndDefault() {
        #expect(PiPPlayback.startsAutomatically(autoStart: true, liveShown: true))
        #expect(!PiPPlayback.startsAutomatically(autoStart: false, liveShown: true))
        #expect(!PiPPlayback.startsAutomatically(autoStart: true, liveShown: false))
        #expect(PiPPlayback.autoStart(stored: nil))
        #expect(!PiPPlayback.autoStart(stored: false))
    }

    @Test func storedLiveValuesAreParsedLikeTheLiveScreen() {
        #expect(LiveScreen.hero(raw: nil) == .distance)
        #expect(LiveScreen.hero(raw: LiveMetric.pace.rawValue) == .pace)
        #expect(LiveScreen.compactSecondary(raw: nil) == [.time, .pace, .heartRate])
        #expect(LiveScreen.compactSecondary(raw: "strokes,time") == [.time, .pace, .heartRate])
    }
}
