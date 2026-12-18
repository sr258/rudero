/// Runs operations one after the other, in the order they were sent, from any thread.
/// Each operation carries its own isolation (`{ @RowerActor in ... }`, `{ @MainActor in ... }`).
///
/// Separate `Task`s have no order guarantee; this keeps commands (level +, level +, End) and
/// CoreBluetooth callbacks (frame chunks) in order across actors.
public final class OrderedTasks: Sendable {
    public typealias Operation = @Sendable () async -> Void

    private let continuation: AsyncStream<Operation>.Continuation

    public init() {
        let (stream, continuation) = AsyncStream<Operation>.makeStream()
        self.continuation = continuation
        Task {
            for await operation in stream { await operation() }
        }
    }

    deinit {
        continuation.finish()
    }

    public func send(_ operation: @escaping Operation) {
        continuation.yield(operation)
    }

    /// Returns when every operation sent before this call has finished.
    public func idle() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            send { done.resume() }
        }
    }
}
