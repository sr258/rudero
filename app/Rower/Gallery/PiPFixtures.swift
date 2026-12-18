#if DEBUG
import RowerKit

/// Picture in Picture window states (S11 Decision 18), built through `PiPContent.make` like the app.
extension Fixtures {
    enum PiPState { case running, paused, connectionLost, interval, program, ghost, justRow, targetReached, cooldown, manual, zoneHero, zoneSecondary }

    @MainActor static func pip(_ state: PiPState) -> PiPContent {
        let slots: [LiveMetric] = [.time, .pace, .heartRate]
        func make(_ snapshot: SessionSnapshot, hero: LiveMetric = .distance, ghost: GhostStatus? = nil,
                  cooldown: LiveCooldown? = nil, info: DeviceInfo = .fallback, zone: Int? = nil,
                  secondary: [LiveMetric]? = nil) -> PiPContent {
            PiPContent.make(snapshot: snapshot, hero: hero, secondary: secondary ?? slots, cooldown: cooldown, ghost: ghost,
                            deviceInfo: info, heartRateZone: zone)
        }
        let target = SessionTarget.distance(meters: 5_000)
        let running = snapshot(target: target, progress: 0.496, remaining: 2_520)
        switch state {
        case .running:
            return make(running)
        case .paused:
            var paused = running
            paused.phase = .paused(.user)
            paused.pace = nil
            return make(paused)
        case .connectionLost:
            var lost = running
            lost.phase = .paused(.connection)
            lost.strokeRate = nil
            lost.pace = nil
            return make(lost)
        case .interval:
            return make(intervalSnapshot(intervalWork), hero: .time)
        case .program:
            return make(programSnapshot(programStatus), hero: .time)
        case .ghost:
            return make(ghostSnapshot(own: 0.45), ghost: ghostStatus(lead: 12, own: 0.45, ghost: 0.4))
        case .justRow:
            return make(snapshot())
        case .targetReached:
            let model = cooldownOffer()
            return make(model.snapshot, cooldown: model.cooldown)
        case .cooldown:
            let model = cooldownActive()
            return make(model.snapshot, hero: .time, cooldown: model.cooldown)
        case .zoneHero:
            return make(snapshot(heartRate: 156, target: target, progress: 0.496, remaining: 2_520),
                        hero: .heartRate, zone: 4)
        case .zoneSecondary:
            // Heart rate in the second slot: the phone layout shows only two values.
            return make(running, zone: 3, secondary: [.time, .heartRate, .pace])
        case .manual:
            let info = DeviceInfo(isMetric: true, kind: .manual, typeCode: 0x56, levelRange: 1...24)
            return make(running, info: info)
        }
    }

    /// The running distance workout at `level` on a motorised rower with `range` (pointer states, S11a Decision 1).
    @MainActor static func pipLevel(_ level: Int, range: ClosedRange<Int>) -> PiPContent {
        let info = DeviceInfo(isMetric: true, kind: .motorised, typeCode: 0x52, levelRange: range)
        return PiPContent.make(
            snapshot: snapshot(level: level, target: .distance(meters: 5_000), progress: 0.496, remaining: 2_520),
            hero: .distance, secondary: [.time, .pace, .heartRate], cooldown: nil, ghost: nil, deviceInfo: info)
    }
}
#endif
