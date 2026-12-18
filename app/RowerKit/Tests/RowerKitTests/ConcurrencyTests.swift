import Dispatch
import Foundation
import Testing
@testable import RowerKit

/// NFR-24: the devices, parsing and the engine run on `RowerActor`, never on the main thread.
struct ConcurrencyTests {
    @Test func rowerActorRunsOnItsQueueNotOnMain() async {
        let (main, queue) = await Task { @RowerActor in
            (Self.isMainThread(), Self.isOnRowerQueue())
        }.value
        #expect(!main)
        #expect(queue)
    }

    /// The demo rower's 1 s tick parses its frames through `RowerLink` on `RowerActor`.
    @RowerActor @Test func demoRowerParsesOffTheMainThread() async throws {
        let log = CallLog()
        let rower = DemoRower()
        rower.onChange = { log.record(mainThread: Self.isMainThread(), onQueue: Self.isOnRowerQueue()) }
        rower.start()
        for _ in 0..<30 where rower.reading == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        rower.stop()
        #expect(rower.reading != nil)
        #expect(log.calls > 0)
        #expect(!log.anyOnMain)
        #expect(log.allOnRowerQueue)
    }

    @Test func orderedTasksKeepsOrderAcrossIsolations() async {
        let tasks = OrderedTasks()
        let log = OrderLog()
        for index in 0..<50 {
            if index.isMultiple(of: 2) {
                tasks.send { @RowerActor in await log.append(index) }
            } else {
                tasks.send { @MainActor in await log.append(index) }
            }
        }
        await tasks.idle()
        #expect(await log.values == Array(0..<50))
    }

    @Test func throttleRunsOnceAtOnceAndOnceAtTheEnd() async throws {
        let counter = await Counter()
        let throttle = await Throttle(interval: .milliseconds(200)) { counter.value += 1 }
        await throttle.trigger()
        #expect(await counter.value == 1)
        await throttle.trigger()
        await throttle.trigger()
        #expect(await counter.value == 1)
        try await Task.sleep(for: .milliseconds(400))
        #expect(await counter.value == 2)
        await throttle.trigger()
        await throttle.flush()
        #expect(await counter.value >= 3)
    }

    private nonisolated static func isMainThread() -> Bool { pthread_main_np() != 0 }

    private nonisolated static func isOnRowerQueue() -> Bool {
        // `dispatchPrecondition` would crash the test; compare the current queue's label instead.
        String(cString: __dispatch_queue_get_label(nil)) == RowerActor.queue.label
    }
}

@RowerActor private final class Counter {
    var value = 0
}

private actor OrderLog {
    var values: [Int] = []
    func append(_ value: Int) { values.append(value) }
}

@RowerActor private final class CallLog {
    var calls = 0
    var anyOnMain = false
    var allOnRowerQueue = true

    func record(mainThread: Bool, onQueue: Bool) {
        calls += 1
        anyOnMain = anyOnMain || mainThread
        allOnRowerQueue = allOnRowerQueue && onQueue
    }
}
