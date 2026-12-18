/// Runs `action` at most once per `interval` (NFR-24: the UI gets snapshots at most ~10 Hz).
/// The first trigger runs at once; triggers within the interval run once at its end, so the
/// last change is never lost.
@RowerActor public final class Throttle {
    public let interval: Duration
    private let action: @RowerActor () -> Void
    private var lastRun: ContinuousClock.Instant?
    private var pending: Task<Void, Never>?

    public init(interval: Duration = .milliseconds(100), action: @escaping @RowerActor () -> Void) {
        self.interval = interval
        self.action = action
    }

    deinit {
        pending?.cancel()
    }

    public func trigger() {
        guard pending == nil else { return }
        let now = ContinuousClock.now
        if let lastRun, now - lastRun < interval {
            let due = lastRun + interval
            pending = Task { [weak self] in
                try? await Task.sleep(until: due, clock: .continuous)
                guard let self, !Task.isCancelled else { return }
                self.flush()
            }
        } else {
            run(at: now)
        }
    }

    /// Runs the action now and drops a pending run.
    public func flush() {
        pending?.cancel()
        pending = nil
        run(at: .now)
    }

    private func run(at now: ContinuousClock.Instant) {
        lastRun = now
        action()
    }
}
