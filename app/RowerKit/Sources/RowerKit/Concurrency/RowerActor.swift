import Dispatch

/// The actor of everything that is not UI (NFR-24): Bluetooth, frame parsing, the session
/// engine and recording. Its executor is one serial dispatch queue, which is also the
/// CoreBluetooth delegate queue, so CoreBluetooth objects are only touched on that queue.
///
/// CoreBluetooth callbacks arrive on `queue` but outside a Swift job; they enter the actor
/// through `OrderedTasks` (no `assumeIsolated`, which needs iOS 18 for a dispatch queue).
@globalActor public actor RowerActor {
    public static let shared = RowerActor()
    public static let queue = DispatchSerialQueue(label: "de.rettig.rower.devices", qos: .userInitiated)

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        Self.queue.asUnownedSerialExecutor()
    }
}
