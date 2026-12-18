import AVFoundation
import Foundation
import os
import RowerKit
#if os(iOS)
import AudioToolbox
#else
import AppKit
#endif

/// Timing logs of the announcer's setup and cues (S09c F1), so
/// `log stream --predicate 'subsystem == "de.rettig.rower" AND category == "Audio"'` shows where
/// the time before the first announcement goes (category, voice lookup, voice load, activation).
enum AudioTrace {
    nonisolated private static let logger = Logger(subsystem: "de.rettig.rower", category: "Audio")

    nonisolated static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

    nonisolated static func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds &- start) / 1_000_000
    }

    /// Logs "<step>: <ms> ms".
    nonisolated static func log(_ step: String, since start: UInt64) {
        let ms = milliseconds(since: start)
        logger.info("\(step, privacy: .public): \(ms, format: .fixed(precision: 1), privacy: .public) ms")
    }
}

/// The audio session calls of the announcer, off the main thread (NFR-24, S09c Decision 15).
protocol AudioSessionControlling: Sendable {
    /// Sets the category for spoken prompts; called when a session starts.
    func prepare() async
    /// Activates the session for speaking (ducks other audio).
    func activate() async
    /// Ends the ducking; `false` when the session was still busy.
    func deactivate() async -> Bool
}

/// `AVAudioSession` on its own serial queue: never on the main thread, and never blocking a Swift
/// concurrency thread. The Mac has no audio session; every call does nothing there.
final class AudioSessionController: AudioSessionControlling {
    private let queue = DispatchQueue(label: "de.rettig.rower.audioSession", qos: .userInitiated)

    func prepare() async {
        #if os(iOS)
        await run("audio category") {
            // `.duckOthers` implies mixing; `.mixWithOthers` stays explicit (Decision 25).
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt,
                                                             options: [.mixWithOthers, .duckOthers])
        }
        #endif
    }

    func activate() async {
        #if os(iOS)
        // Every time, not only once: an interruption (call, Siri) deactivates the session.
        await run("audio activation") { try? AVAudioSession.sharedInstance().setActive(true) }
        #endif
    }

    func deactivate() async -> Bool {
        #if os(iOS)
        return await run("audio deactivation") {
            (try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)) != nil
        }
        #else
        return true
        #endif
    }

    /// Runs `work` on the queue and logs how long it took, including the wait for the queue.
    private func run<T: Sendable>(_ step: String, _ work: @escaping @Sendable () -> T) async -> T {
        let start = AudioTrace.now()
        return await withCheckedContinuation { continuation in
            queue.async {
                let result = work()
                AudioTrace.log(step, since: start)
                continuation.resume(returning: result)
            }
        }
    }
}

/// Loads the voice before the first announcement (S09c F1): the first `speak` otherwise pays for
/// the voice lookup and for loading the voice in the speech service, which took ~15 s on a device
/// with the debugger attached.
protocol SpeechPreparing: Sendable {
    /// Finds the voice and loads it, off the main thread; returns the voice identifier, `nil` for
    /// the system voice of the voice language.
    func prepare() async -> String?
}

/// `SpeechPreparing` on its own serial queue: looks up the best voice, then renders a short text
/// with it into buffers that are never played (`AVSpeechSynthesizer.write`), so the speech
/// service has the voice loaded. Nothing is heard and the audio session is not touched.
final class SpeechPreparer: SpeechPreparing {
    private let queue = DispatchQueue(label: "de.rettig.rower.speech", qos: .userInitiated)
    /// The render must not hold back the first announcement for ever.
    private let renderTimeout: DispatchTimeInterval = .seconds(5)

    func prepare() async -> String? {
        let start = AudioTrace.now()
        let identifier: String? = await withCheckedContinuation { continuation in
            queue.async {
                let lookup = AudioTrace.now()
                let identifier = Announcer.bestVoiceIdentifier()
                AudioTrace.log("voice lookup", since: lookup)
                continuation.resume(returning: identifier)
            }
        }
        await render(identifier)
        AudioTrace.log("voice warm-up total", since: start)
        return identifier
    }

    private func render(_ identifier: String?) async {
        let queue = queue
        let timeout = renderTimeout
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                let start = AudioTrace.now()
                let done = OSAllocatedUnfairLock(initialState: false)
                let finish: @Sendable (String) -> Void = { step in
                    let first = done.withLock { finished in
                        defer { finished = true }
                        return !finished
                    }
                    guard first else { return }
                    AudioTrace.log(step, since: start)
                    continuation.resume()
                }
                let synthesizer = AVSpeechSynthesizer()
                let utterance = AVSpeechUtterance(string: Announcer.completeText)
                utterance.voice = Announcer.voice(identifier: identifier)
                synthesizer.write(utterance) { _ in
                    // Keeps the synthesizer alive until it rendered; the first buffer means the
                    // voice is loaded.
                    _ = synthesizer
                    finish("voice load (first rendered buffer)")
                }
                queue.asyncAfter(deadline: .now() + timeout) { finish("voice load timed out") }
            }
        }
    }
}

/// Sounds and spoken announcements during interval workouts (S06 Decisions 25, 26; UC-10 AC4).
///
/// iOS: speech runs through a `.playback` / `.voicePrompt` audio session that mixes with and
/// ducks other audio (e.g. a video); it is activated for speaking and deactivated with
/// `.notifyOthersOnDeactivation` once the synthesizer is done, so the ducking ends.
///
/// The session calls run in `AudioSessionController` (S09c Decision 15): the category is set when
/// a session starts, not at launch. Every cue goes through one ordered chain that first awaits
/// that preparation (and, for speech, the activation): a cue that comes earlier waits, it is
/// never dropped. The voice is looked up and loaded once, when the first session is set up
/// (S09c F1); a speech cue that comes earlier waits for it, in order.
@MainActor
final class Announcer: NSObject {
    enum Cue: Equatable, Sendable {
        case phaseSound, tick, targetSound
        case speech(String)
    }

    static let phaseSoundKey = "announce.phaseSound"
    static let voiceKey = "announce.voice"

    /// Language of the voice and of its duration words, from the String Catalog, so the voice
    /// always speaks the language of the announcement texts. A localization without voice texts
    /// (e.g. German before S12) shows the English keys, so it falls back to "en".
    nonisolated static var voiceLanguage: String { String(localized: "announce.voiceLanguage", defaultValue: "en") }
    nonisolated static var voiceLocale: Locale { Locale(identifier: voiceLanguage) }

    private var synthesizer: AVSpeechSynthesizer?
    /// The voice found by the warm-up; `nil` before it is done or for the system voice.
    private var voice: AVSpeechSynthesisVoice?
    /// When the last utterance was handed to the synthesizer (timing log).
    private var lastSpeakAt: UInt64 = 0
    /// Utterances queued and not yet finished or cancelled; the audio session stays active
    /// (ducking) while this is above zero.
    private var pending = 0
    private let audioSession: any AudioSessionControlling
    private let speechSetup: any SpeechPreparing
    /// Replaces the real sounds and speech (tests).
    private let output: ((Cue) -> Void)?
    /// The category of the current session; `nil` before the first session or cue.
    private var prepared: Task<Void, Never>?
    /// The voice warm-up; runs once per announcer, speech cues wait for it.
    private var voiceReady: Task<Void, Never>?
    /// The last queued cue or deactivation; each waits for the one before (order is kept).
    private var chain: Task<Void, Never>?

    init(audioSession: any AudioSessionControlling = AudioSessionController(),
         speechSetup: any SpeechPreparing = SpeechPreparer(),
         output: ((Cue) -> Void)? = nil) {
        self.audioSession = audioSession
        self.speechSetup = speechSetup
        self.output = output
    }

    /// A session was set up (the live screen opens, before Start): set the audio session category
    /// and warm up the voice off the main thread, so the first cue does not pay for them.
    func sessionStarted() {
        let audioSession = audioSession
        prepared = Task { await audioSession.prepare() }
        warmUpVoice()
    }

    /// Looks up and loads the voice once per announcer (S09c F1); later calls do nothing.
    func warmUpVoice() {
        guard voiceReady == nil else { return }
        if output == nil, synthesizer == nil { _ = makeSynthesizer() }
        let speechSetup = speechSetup
        voiceReady = Task { [weak self] in
            let identifier = await speechSetup.prepare()
            guard let self, self.output == nil else { return }
            self.voice = Self.voice(identifier: identifier)
        }
    }

    /// A session ended: the ducking ends unless an announcement ("Workout complete") still speaks;
    /// then it ends after that one.
    func sessionEnded() {
        deactivateWhenDone()
    }

    func phaseSound() { cue(.phaseSound) }
    func tick() { cue(.tick) }
    func targetSound() { cue(.targetSound) }
    func speak(_ text: String) { cue(.speech(text)) }

    /// Waits until every queued cue was played (tests).
    func idle() async {
        await chain?.value
    }

    private func cue(_ cue: Cue) {
        let queuedAt = AudioTrace.now()
        var voiceReady: Task<Void, Never>?
        if case .speech = cue {
            pending += 1
            warmUpVoice()
            voiceReady = self.voiceReady
        }
        let ready = prepared ?? {
            // A cue without `sessionStarted()` still gets the category.
            let audioSession = audioSession
            let task = Task { await audioSession.prepare() }
            prepared = task
            return task
        }()
        let audioSession = audioSession
        enqueue { [weak self] in
            await ready.value
            if let voiceReady {
                await voiceReady.value
                await audioSession.activate()
            }
            AudioTrace.log("cue \(cue.traceName) played after", since: queuedAt)
            self?.perform(cue)
        }
    }

    private func perform(_ cue: Cue) {
        if let output {
            output(cue)
            return
        }
        switch cue {
        case .phaseSound:
            #if os(iOS)
            AudioServicesPlaySystemSound(1057)
            #else
            NSSound.beep()
            #endif
        case .tick:
            #if os(iOS)
            AudioServicesPlaySystemSound(1103)
            #else
            NSSound(named: "Tink")?.play()
            #endif
        case .targetSound:
            #if os(iOS)
            AudioServicesPlaySystemSound(1025)
            #else
            NSSound.beep()
            #endif
        case .speech(let text):
            let synthesizer = synthesizer ?? makeSynthesizer()
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice ?? Self.voice(identifier: nil)
            // Slightly slower than default sounds less hurried.
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
            lastSpeakAt = AudioTrace.now()
            synthesizer.speak(utterance)
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = chain
        chain = Task {
            await previous?.value
            await operation()
        }
    }

    /// Identifier of the best installed voice for the voice language (premium, then enhanced;
    /// `nil` for the system default; K19), preferring the user's region (en-US vs. en-GB) when it
    /// speaks that language. Slow on first use (it lists the voice folders), so it runs in the warm-up.
    /// `AVSpeechSynthesisVoice.quality` is available since iOS 9 / macOS 10.14.
    nonisolated static func bestVoiceIdentifier() -> String? {
        let installed = AVSpeechSynthesisVoice.speechVoices()
        let candidates = installed.map { voice in
            VoiceCandidate(id: voice.identifier, language: voice.language, quality: voiceQuality(voice.quality))
        }
        var wanted = voiceLanguage
        if Locale.current.language.languageCode?.identifier == wanted,
           let region = Locale.current.region?.identifier {
            wanted += "-\(region)"
        }
        return VoiceSelection.best(for: wanted, in: candidates)?.id
    }

    /// The voice with `identifier`, else the system voice of the voice language.
    nonisolated static func voice(identifier: String?) -> AVSpeechSynthesisVoice? {
        identifier.flatMap(AVSpeechSynthesisVoice.init(identifier:)) ?? AVSpeechSynthesisVoice(language: voiceLanguage)
    }

    nonisolated private static func voiceQuality(_ quality: AVSpeechSynthesisVoiceQuality) -> VoiceQuality {
        switch quality {
        case .premium: .premium
        case .enhanced: .enhanced
        default: .standard
        }
    }

    private func makeSynthesizer() -> AVSpeechSynthesizer {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        self.synthesizer = synthesizer
        return synthesizer
    }

    /// Ends the ducking once nothing is queued to speak. In the chain, so it never overtakes a
    /// later activation. Deactivating right after the synthesizer finished can fail while its
    /// audio I/O is still running (`isBusy`), so it is retried a few times.
    private func deactivateWhenDone(attempt: Int = 0) {
        guard pending == 0 else { return }
        let audioSession = audioSession
        enqueue { [weak self] in
            guard let self, self.pending == 0 else { return }
            guard await !audioSession.deactivate(), attempt < 3 else { return }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                self?.deactivateWhenDone(attempt: attempt + 1)
            }
        }
    }

    /// After the last queued utterance: end the ducking.
    private func speechEnded() {
        pending = max(0, pending - 1)
        deactivateWhenDone()
    }

    // MARK: - Texts (Decision 26)

    /// "Work, 3 of 8, 1 minute" / "Rest, 500 meters".
    static func phaseText(_ phase: PlannedPhase, repetitions: Int) -> String {
        let length = lengthText(phase.phase.length)
        if phase.isWork {
            return String(localized: "Work, \(phase.repetition) of \(repetitions), \(length)")
        }
        return String(localized: "Rest, \(length)")
    }

    nonisolated static var completeText: String { String(localized: "Workout complete") }

    static func lengthText(_ length: PhaseLength) -> String {
        switch length {
        case .time(let seconds):
            Duration.seconds(seconds).formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(voiceLocale))
        case .distance(let meters):
            String(localized: "\(meters) meters")
        }
    }
}

extension Announcer.Cue {
    /// Name in the timing log; the spoken text stays out of the log.
    nonisolated var traceName: String {
        switch self {
        case .phaseSound: "phaseSound"
        case .tick: "tick"
        case .targetSound: "targetSound"
        case .speech: "speech"
        }
    }
}

extension Announcer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in AudioTrace.log("speech audible after speak()", since: self.lastSpeakAt) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speechEnded() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speechEnded() }
    }
}
