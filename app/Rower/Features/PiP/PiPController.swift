#if os(iOS)
import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import Observation
import os
import RowerKit
import SwiftUI
import UIKit

/// Picture in Picture of the live values (UC-29, S11 Decisions 9–11, 14, 15). Renders
/// `PiPContentView` once per second into an `AVSampleBufferDisplayLayer` that backs a sample-buffer
/// PiP window. Reads the session itself (no view callbacks), so frames keep coming while another
/// app is full screen. Built from the S01 spike (ADR 0003).
@MainActor @Observable
final class PiPController {
    /// The device can show PiP at all.
    let isSupported: Bool
    /// PiP could start now (the layer is in a window, live screen shown).
    private(set) var isPossible = false
    private(set) var isActive = false
    /// The last start failed; cleared on the next start (Display sheet footer, Decision 17).
    private(set) var lastStartFailed = false

    /// "Start when leaving Rudero" (`live.pipAutoStart`, default on).
    var autoStart: Bool { PiPPlayback.autoStart(stored: defaults.object(forKey: PiPPlayback.autoStartKey) as? Bool) }

    /// The layer the live screen hosts (`PiPLayerHost`).
    @ObservationIgnored let layer = AVSampleBufferDisplayLayer()

    /// What the comparisons on each tick and each session change look at (Decision 11).
    private struct StateKey: Equatable {
        var liveShown: Bool
        var phase: SessionPhase?
        var cooldown: Int // 0 none, 1 offer, 2 active
    }

    /// 300 × 169 pt (iPhone: 200 × 113 pt, wide strip: 600 × 100 pt) at 2×.
    static let renderScale: CGFloat = 2
    /// The iPad offers the format "Wide" (UC-29 AC9d); the iPhone keeps its own drawing.
    let offersFormat = PiPFormat.isOffered(isPad: UIDevice.current.userInterfaceIdiom == .pad)
    @ObservationIgnored private let isPhone = UIDevice.current.userInterfaceIdiom == .phone
    /// The drawing of the next frame (S11a Decision 4, S11c Decision 14): the device's, and on the iPad
    /// the stored format, read on every frame. The PiP window size is unknown to the app.
    var variant: PiPLayoutVariant {
        let format = offersFormat ? PiPFormat(stored: defaults.string(forKey: PiPFormat.key)) : .standard
        return .variant(isPhone: isPhone, format: format)
    }

    @ObservationIgnored private weak var session: SessionController?
    @ObservationIgnored private weak var device: DeviceManager?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var delegate: PiPDelegate?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastKey = StateKey(liveShown: false, phase: nil, cooldown: 0)
    @ObservationIgnored private let logger = Logger(subsystem: "de.rettig.rower", category: "PiP")
    #if DEBUG
    /// `-pipSimulateStartFailure`: the next start fails once (S11a Decision 3).
    @ObservationIgnored private var simulateStartFailure = false
    #endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isSupported = AVPictureInPictureController.isPictureInPictureSupported()
        layer.videoGravity = .resizeAspect
        #if DEBUG
        simulateStartFailure = LaunchOptions.simulatePiPStartFailure
        #endif
    }

    // MARK: Public interface

    /// Connects the controller to the app's session and device (once, from `RowerApp`).
    func attach(session: SessionController, device: DeviceManager) {
        self.session = session
        self.device = device
        observeSession()
        sessionChanged()
    }

    /// "Show Picture in Picture" on. Never off the live screen (Decision 15).
    func start() {
        lastStartFailed = false
        guard liveShown else { return }
        setUpIfNeeded()
        guard let pipController else { return }
        render()
        #if DEBUG
        if simulateStartFailure {
            simulateStartFailure = false
            startFailed("simulated by -pipSimulateStartFailure")
            return
        }
        #endif
        pipController.startPictureInPicture()
    }

    func stop() {
        pipController?.stopPictureInPicture()
    }

    // MARK: Session state

    private var liveShown: Bool {
        guard let session else { return false }
        return PiPPlayback.liveShown(hasEngine: session.hasEngine, hasCooldown: session.hasCooldown,
                                     hasSummary: session.summary != nil)
    }

    private var stateKey: StateKey {
        let cooldown: Int
        switch session?.cooldown {
        case nil: cooldown = 0
        case .offer: cooldown = 1
        case .active: cooldown = 2
        }
        return StateKey(liveShown: liveShown, phase: session?.snapshot?.phase, cooldown: cooldown)
    }

    /// Re-registers after every change: `withObservationTracking` fires once.
    private func observeSession() {
        guard let session else { return }
        withObservationTracking {
            _ = session.hasEngine
            _ = session.hasCooldown
            _ = session.summary
            _ = session.snapshot?.phase
            _ = session.cooldown
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.sessionChanged()
                self?.observeSession()
            }
        }
    }

    /// Phase, cooldown or live screen changed: starts or stops the timer, renders at once and
    /// updates the play/pause button.
    private func sessionChanged() {
        let key = stateKey
        guard key != lastKey else { return }
        let wasShown = lastKey.liveShown
        lastKey = key
        if key.liveShown {
            if !wasShown { liveScreenAppeared() }
            refresh()
            if rendersFrames { render() }
            updatePlaybackState()
        } else if wasShown {
            liveScreenGone()
        }
    }

    private var rendersFrames: Bool {
        PiPPlayback.rendersFrames(liveShown: liveShown, active: isActive, possible: isPossible, autoStart: autoStart)
    }

    private func liveScreenAppeared() {
        setUpIfNeeded()
        // One frame at once, so the layer has content before PiP is possible or started.
        render()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated { self.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Summary, discard or cancel: PiP closes, nothing is rendered any more (Decision 15).
    private func liveScreenGone() {
        // A failed start belongs to this session; the next one starts without the red footer.
        lastStartFailed = false
        timer?.invalidate()
        timer = nil
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        pipController?.stopPictureInPicture()
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        refresh()
    }

    private func tick() {
        sessionChanged()
        refresh()
        if rendersFrames { render() }
    }

    private func refresh() {
        let possible = pipController?.isPictureInPicturePossible ?? false
        let active = pipController?.isPictureInPictureActive ?? false
        if isPossible != possible { isPossible = possible }
        if isActive != active { isActive = active }
        let automatic = PiPPlayback.startsAutomatically(autoStart: autoStart, liveShown: liveShown)
        if let pipController, pipController.canStartPictureInPictureAutomaticallyFromInline != automatic {
            pipController.canStartPictureInPictureAutomaticallyFromInline = automatic
        }
    }

    /// The AVKit controller is created on the first live screen, not at launch.
    private func setUpIfNeeded() {
        guard isSupported, pipController == nil else { return }
        let delegate = PiPDelegate(owner: self)
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer, playbackDelegate: delegate)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.requiresLinearPlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.delegate = delegate
        self.delegate = delegate
        pipController = controller
        delegate.setPaused(isPlaybackPaused)
    }

    /// Hands the play/pause state to the delegate (read there off the main actor) and lets AVKit ask again.
    private func updatePlaybackState() {
        delegate?.setPaused(isPlaybackPaused)
        pipController?.invalidatePlaybackState()
    }

    // MARK: Delegate callbacks (main thread)

    fileprivate var isPlaybackPaused: Bool {
        PiPPlayback.isPaused(phase: session?.snapshot?.phase, cooldown: session?.cooldown != nil)
    }

    fileprivate func setPlaying(_ playing: Bool) {
        guard let session else { return }
        switch PiPPlayback.action(setPlaying: playing, phase: session.snapshot?.phase,
                                  cooldown: session.cooldown != nil) {
        case .pause: session.pause()
        case .resume: session.resume()
        case nil: break
        }
        updatePlaybackState()
    }

    fileprivate func pipStateChanged() {
        refresh()
        if rendersFrames { render() }
    }

    fileprivate func startFailed(_ message: String) {
        lastStartFailed = true
        logger.error("PiP failed to start: \(message, privacy: .public)")
        refresh()
    }

    // MARK: Rendering

    private func render() {
        guard let session, let snapshot = session.snapshot, let device else { return }
        let content = PiPContent.make(
            snapshot: snapshot,
            hero: LiveScreen.hero(raw: defaults.string(forKey: "live.hero")),
            secondary: LiveScreen.compactSecondary(raw: defaults.string(forKey: "live.compactSecondary")),
            cooldown: session.cooldown, ghost: session.ghostStatus, deviceInfo: device.device.effectiveInfo,
            heartRateZone: LiveScreen.heartRateZone(heartRate: snapshot.heartRate,
                                                    profile: Profile.stored(in: defaults), year: CurrentYear.value))
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed {
            logger.error("Display layer failed: \(renderer.error?.localizedDescription ?? "unknown", privacy: .public)")
            renderer.flush()
        }
        guard let buffer = makeSampleBuffer(content) else { return }
        renderer.enqueue(buffer)
    }

    /// The scheme of the next frame (UC-29 AC9c): the PiP setting, read on every frame; "Like app"
    /// follows the app appearance, or the system appearance from the app's window scene.
    private var colorScheme: ColorScheme {
        let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        let system: ColorScheme = scene?.traitCollection.userInterfaceStyle == .dark ? .dark : .light
        return PiPAppearance(stored: defaults.string(forKey: PiPAppearance.key))
            .scheme(app: AppAppearance(stored: defaults.string(forKey: AppAppearance.key)), system: system)
    }

    private func makeSampleBuffer(_ content: PiPContent) -> CMSampleBuffer? {
        let variant = variant
        guard let image = PiPContentView.renderImage(content, variant: variant, scheme: colorScheme,
                                                     scale: Self.renderScale),
              let pixelBuffer = Self.makePixelBuffer(from: image) else {
            logger.error("Could not render a PiP frame")
            return nil
        }
        do {
            let format = try CMVideoFormatDescription(imageBuffer: pixelBuffer)
            let timing = CMSampleTimingInfo(
                duration: .invalid,
                presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                decodeTimeStamp: .invalid)
            let sampleBuffer = try CMSampleBuffer(imageBuffer: pixelBuffer, formatDescription: format,
                                                  sampleTiming: timing)
            if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true)
                as? [NSMutableDictionary], let first = attachments.first {
                first[kCMSampleAttachmentKey_DisplayImmediately] = true
            }
            return sampleBuffer
        } catch {
            logger.error("Could not create a sample buffer: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// A BGRA pixel buffer of the image's size (600 × 338 px, iPhone 400 × 226 px).
    private static func makePixelBuffer(from image: CGImage) -> CVPixelBuffer? {
        let width = image.width
        let height = image.height
        let attributes: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                         attributes as CFDictionary, &buffer)
        guard status == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}

/// AVKit delegate. AVKit does not document the callback thread (the spike saw the main thread on the
/// iPad 6), so nothing here traps off the main thread: the play/pause state is a locked copy the
/// controller keeps current, and the other callbacks run on the main actor, at once when already there.
@MainActor
private final class PiPDelegate: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate,
    AVPictureInPictureControllerDelegate {
    private weak var owner: PiPController?
    /// `isPlaybackPaused` of the controller, readable from any thread.
    private nonisolated let paused = OSAllocatedUnfairLock(initialState: false)

    init(owner: PiPController) {
        self.owner = owner
    }

    func setPaused(_ value: Bool) {
        paused.withLock { $0 = value }
    }

    private nonisolated func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            Task { @MainActor in work() }
        }
    }

    // MARK: AVPictureInPictureSampleBufferPlaybackDelegate

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool
    ) {
        onMain { [self] in owner?.setPlaying(playing) }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        // Live content: no scrubbing or skipping.
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        paused.withLock { $0 }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }

    // MARK: AVPictureInPictureControllerDelegate

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        onMain { [self] in owner?.pipStateChanged() }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        onMain { [self] in owner?.pipStateChanged() }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        let message = error.localizedDescription
        onMain { [self] in owner?.startFailed(message) }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}
#endif
