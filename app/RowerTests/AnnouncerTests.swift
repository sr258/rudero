import Foundation
import Testing
@testable import Rower

/// The announcer's audio session work (NFR-24, S09c Decision 15): it runs off the main thread,
/// starts with the session, and a cue that comes before it is done waits for it.
@MainActor
struct AnnouncerTests {
    @Test func cueBeforeActivationIsPlayedAfterIt() async {
        let session = GatedAudioSession()
        var played: [Announcer.Cue] = []
        let announcer = Announcer(audioSession: session, speechSetup: ReadySpeech(), output: { played.append($0) })

        announcer.sessionStarted()
        announcer.phaseSound()
        announcer.speak("Work, 1 of 3, 10 seconds")
        await session.waitUntilPreparing()
        for _ in 0..<20 { await Task.yield() }
        #expect(played.isEmpty)

        await session.release()
        await announcer.idle()
        #expect(played == [.phaseSound, .speech("Work, 1 of 3, 10 seconds")])
        #expect(await session.calls == ["prepare", "activate"])
    }

    @Test func cuesKeepTheirOrder() async {
        let session = GatedAudioSession()
        await session.release()
        var played: [Announcer.Cue] = []
        let announcer = Announcer(audioSession: session, speechSetup: ReadySpeech(), output: { played.append($0) })

        announcer.sessionStarted()
        announcer.tick()
        announcer.speak("Rest, 200 meters")
        announcer.tick()
        announcer.targetSound()
        await announcer.idle()
        #expect(played == [.tick, .speech("Rest, 200 meters"), .tick, .targetSound])
    }

    @Test func cueWithoutSessionStartStillPreparesFirst() async {
        let session = GatedAudioSession()
        await session.release()
        var played: [Announcer.Cue] = []
        let announcer = Announcer(audioSession: session, speechSetup: ReadySpeech(), output: { played.append($0) })

        announcer.speak("Workout complete")
        await announcer.idle()
        #expect(played == [.speech("Workout complete")])
        #expect(await session.calls == ["prepare", "activate"])
    }
}

extension AnnouncerTests {
    /// The ducking ends at session end after the queued cues, but not while an announcement
    /// still speaks (it ends after that one, Decision 25).
    @Test func sessionEndDeactivatesAfterCuesUnlessSpeaking() async {
        let session = GatedAudioSession()
        await session.release()
        let announcer = Announcer(audioSession: session, speechSetup: ReadySpeech(), output: { _ in })
        announcer.sessionStarted()
        announcer.tick()
        announcer.sessionEnded()
        await announcer.idle()
        #expect(await session.calls == ["prepare", "deactivate"])

        let speaking = GatedAudioSession()
        await speaking.release()
        let other = Announcer(audioSession: speaking, speechSetup: ReadySpeech(), output: { _ in })
        other.sessionStarted()
        other.speak("Workout complete")   // the fake never finishes speaking
        other.sessionEnded()
        await other.idle()
        #expect(await speaking.calls == ["prepare", "activate"])
    }
}

/// The voice warm-up (S09c F1): it runs once, a cue after it does not wait for it again, and a
/// speech cue during it waits and keeps its place in the order.
extension AnnouncerTests {
    @Test func voiceWarmUpRunsOnce() async {
        let speech = GatedSpeech()
        await speech.release()
        let session = GatedAudioSession()
        await session.release()
        let announcer = Announcer(audioSession: session, speechSetup: speech, output: { _ in })

        announcer.sessionStarted()
        announcer.speak("Rest, 200 meters")
        announcer.sessionStarted()
        announcer.warmUpVoice()
        await announcer.idle()
        announcer.speak("Workout complete")
        await announcer.idle()
        #expect(await speech.calls == 1)
    }

    @Test func cueAfterWarmUpDoesNotWaitForSetupAgain() async {
        let speech = GatedSpeech()
        let session = GatedAudioSession()
        await session.release()
        var played: [Announcer.Cue] = []
        let announcer = Announcer(audioSession: session, speechSetup: speech, output: { played.append($0) })

        announcer.sessionStarted()
        await speech.waitUntilPreparing()
        await speech.release()
        announcer.speak("Work, 1 of 3, 10 seconds")
        await announcer.idle()
        // A second setup would block for ever: the gate closes again.
        await speech.close()
        announcer.speak("Rest, 10 seconds")
        await announcer.idle()
        #expect(played == [.speech("Work, 1 of 3, 10 seconds"), .speech("Rest, 10 seconds")])
        #expect(await speech.calls == 1)
    }

    @Test func speechDuringWarmUpWaitsAndKeepsOrder() async {
        let speech = GatedSpeech()
        let session = GatedAudioSession()
        await session.release()
        var played: [Announcer.Cue] = []
        let announcer = Announcer(audioSession: session, speechSetup: speech, output: { played.append($0) })

        announcer.sessionStarted()
        announcer.phaseSound()
        announcer.speak("Work, 1 of 3, 10 seconds")
        announcer.tick()
        await speech.waitUntilPreparing()
        for _ in 0..<20 { await Task.yield() }
        #expect(played == [.phaseSound])

        await speech.release()
        await announcer.idle()
        #expect(played == [.phaseSound, .speech("Work, 1 of 3, 10 seconds"), .tick])
        #expect(await session.calls == ["prepare", "activate"])
    }
}

/// A voice warm-up that is done at once.
private struct ReadySpeech: SpeechPreparing {
    func prepare() async -> String? { nil }
}

/// A fake voice warm-up whose `prepare()` waits until the test releases it.
private actor GatedSpeech: SpeechPreparing {
    private(set) var calls = 0
    private var released = false
    private var gate: CheckedContinuation<Void, Never>?
    private var preparing: [CheckedContinuation<Void, Never>] = []

    func prepare() async -> String? {
        calls += 1
        preparing.forEach { $0.resume() }
        preparing = []
        if !released { await withCheckedContinuation { gate = $0 } }
        return nil
    }

    func release() {
        released = true
        gate?.resume()
        gate = nil
    }

    func close() { released = false }

    func waitUntilPreparing() async {
        guard calls == 0 else { return }
        await withCheckedContinuation { preparing.append($0) }
    }
}

/// A fake audio session whose `prepare()` waits until the test releases it.
private actor GatedAudioSession: AudioSessionControlling {
    private(set) var calls: [String] = []
    private var released = false
    private var gate: CheckedContinuation<Void, Never>?
    private var preparing: [CheckedContinuation<Void, Never>] = []

    func prepare() async {
        calls.append("prepare")
        preparing.forEach { $0.resume() }
        preparing = []
        guard !released else { return }
        await withCheckedContinuation { gate = $0 }
    }

    func activate() async { calls.append("activate") }

    func deactivate() async -> Bool {
        calls.append("deactivate")
        return true
    }

    func release() {
        released = true
        gate?.resume()
        gate = nil
    }

    func waitUntilPreparing() async {
        guard !calls.contains("prepare") else { return }
        await withCheckedContinuation { preparing.append($0) }
    }
}
