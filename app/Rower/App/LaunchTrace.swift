import Darwin
import Foundation
import os

/// Launch measurements (S09 C8, NFR-04/NFR-24): signpost intervals for Instruments and one log
/// line per step with the milliseconds since the process started, so
/// `log stream --predicate 'subsystem == "de.rettig.rower" AND category == "Launch"'` shows the
/// launch timeline without Instruments. Cheap enough to stay in Release.
enum LaunchTrace {
    nonisolated static let signposter = OSSignposter(subsystem: "de.rettig.rower", category: "Launch")
    nonisolated private static let logger = Logger(subsystem: "de.rettig.rower", category: "Launch")
    @MainActor private static var firstFrameLogged = false

    /// Runs `work` inside a signpost interval and logs its duration and end time.
    @discardableResult
    nonisolated static func measure<T>(_ name: StaticString, _ work: () throws -> T) rethrows -> T {
        let state = signposter.beginInterval(name)
        let start = DispatchTime.now().uptimeNanoseconds
        defer {
            signposter.endInterval(name, state)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            logger.info("\(name, privacy: .public): \(ms, format: .fixed(precision: 1), privacy: .public) ms, at \(sinceProcessStart(), format: .fixed(precision: 1), privacy: .public) ms")
        }
        return try work()
    }

    /// `measure` for async work (health sync after the first frame); `work` stays on the caller's actor.
    @discardableResult
    static func measureAsync<T>(_ name: StaticString, isolation: isolated (any Actor)? = #isolation,
                                       _ work: () async throws -> T) async rethrows -> T {
        let state = signposter.beginInterval(name)
        let start = DispatchTime.now().uptimeNanoseconds
        defer {
            signposter.endInterval(name, state)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            logger.info("\(name, privacy: .public): \(ms, format: .fixed(precision: 1), privacy: .public) ms, at \(sinceProcessStart(), format: .fixed(precision: 1), privacy: .public) ms")
        }
        return try await work()
    }

    /// Logs a point in time (milliseconds since the process started).
    nonisolated static func mark(_ name: StaticString) {
        signposter.emitEvent(name)
        logger.info("\(name, privacy: .public) at \(sinceProcessStart(), format: .fixed(precision: 1), privacy: .public) ms")
    }

    /// Logs the first frame once per process (called from the first `onAppear` of the window content).
    @MainActor static func firstFrame() {
        guard !firstFrameLogged else { return }
        firstFrameLogged = true
        mark("first frame")
    }

    /// Milliseconds since the kernel started this process (includes dyld and debugger attach).
    nonisolated static func sinceProcessStart() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_starttime
        let startSeconds = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return (Date().timeIntervalSince1970 - startSeconds) * 1000
    }
}
