// CoreBluetooth types are not Sendable. The managers use `RowerActor.queue`, the executor of
// `RowerActor`: callbacks arrive on that queue and enter the actor in order through
// `callbacks`, so CoreBluetooth objects are only ever touched on that one queue.
@preconcurrency import CoreBluetooth
import Foundation
import os
import RowerKit

/// The real rower over Bluetooth LE (S02 Decisions 15-21).
///
/// Connection flow is our own, not the original app's: scan, connect, subscribe to `FFF1`,
/// and from then on write the full desired state to `FFF1` at least once per second. No
/// `0x40` request is sent and nothing waits for device info. Runs on `RowerActor`, off the
/// main thread (NFR-24); the UI gets `RowerDeviceState` snapshots through `DeviceHub`.
@RowerActor
final class BLERower: NSObject, RowerDevice {
    /// The state of the connection flow; `connection` adds the last unsupported machine.
    private var baseConnection: ConnectionState = .searching
    /// Shown state: *Device not supported* while searching after a non-rower was dropped (S11 Decision 5).
    var connection: ConnectionState {
        .published(base: baseConnection, lastUnsupported: lastUnsupported)
    }
    private(set) var deviceInfo: DeviceInfo?
    private(set) var reading: RowerReading?
    private(set) var lastCommand: [UInt8]?
    private(set) var frameLog: [FrameLogEntry] = []
    /// Name of the remembered rower, shown in Settings; `nil` when none is remembered.
    private(set) var rememberedRowerName: String?
    var desired = DesiredState() {
        didSet {
            guard desired != oldValue else { return }
            if linkUp { sendCommand() }
            sync()
        }
    }
    var onChange: (@RowerActor () -> Void)?

    private static let serviceUUID = CBUUID(string: "FFF0")
    private static let characteristicUUID = CBUUID(string: "FFF1")
    nonisolated private static let rememberedIDKey = "rememberedRowerID"
    nonisolated private static let rememberedNameKey = "rememberedRowerName"
    /// Without a remembered rower: wait this long after the first rower was seen before deciding.
    private static let firstChoiceWindow: Duration = .seconds(2)
    /// With a remembered rower: show the list after this long if only other rowers are seen.
    private static let rememberedChoiceWindow: Duration = .seconds(10)
    /// A rower not advertised for this long is dropped from the choice list (switched off or
    /// out of range), so the user cannot pick one that is gone.
    private static let candidateTimeout: Duration = .seconds(10)
    /// A first connect (*connecting*, not *reconnecting*) without a link after this long is
    /// given up and the search continues (UC-01 AC7).
    private static let connectTimeout: Duration = .seconds(15)
    /// A peripheral whose setup fails this many times in a row is ignored until relaunch (UC-01 AC7).
    private static let maxSetupFailures = 3
    nonisolated private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "de.rettig.rower",
                                       category: "BLE")

    private struct Candidate {
        var peripheral: CBPeripheral
        var name: String
        var rssi: Int
        var lastSeen: Duration
    }

    private let defaultsSuite: String?
    /// Opened on first use on `RowerActor` (`UserDefaults` is not `Sendable`).
    private lazy var defaults = UserDefaults.suite(defaultsSuite)
    private var central: CBCentralManager?
    private var link = RowerLink()
    /// Monotonic origin of all link times. Set once (not in `start()`, unlike S02 Decision 12),
    /// so the link's frame times and watchdog stay consistent across stop/start.
    private let origin = ContinuousClock.now
    private var tickTask: Task<Void, Never>?
    private var isStarted = false

    // Scanning and choosing
    private var rememberedID: UUID?
    private var candidates: [UUID: Candidate] = [:]
    private var scanStartedAt: Duration?
    private var firstRowerSeenAt: Duration?
    /// Non-rower peripherals already logged in this scan (risk: rower not found by name).
    private var loggedOthers: Set<UUID> = []

    // Connection
    private var peripheral: CBPeripheral?
    private var peripheralName = ""
    private var characteristic: CBCharacteristic?
    private var writeType: CBCharacteristicWriteType = .withResponse
    /// Notifications are on; commands are sent and the watchdog runs.
    private var linkUp = false
    /// The current peripheral had a link before (a new link is a reconnect).
    private var hasLinked = false
    /// The pending connect failed; retry on the next tick.
    private var needsConnect = false
    /// Peripheral of the last link; a different one means a different rower (`forgetDevice`).
    private var lastLinkedID: UUID?
    /// Start of the current *connecting* attempt; `nil` once the link is up or while reconnecting.
    private var connectStartedAt: Duration?
    /// The current peripheral becomes the remembered rower once its link is up (S03 Decision 36).
    private var rememberOnLink = false
    /// Consecutive setup failures per peripheral; reset by a link (S03 Decision 35).
    private var setupFailures: [UUID: Int] = [:]
    /// Peripherals that failed setup too often; skipped until the app is relaunched.
    private var ignoredIDs: Set<UUID> = []
    /// Consoles of other Cardiofit machines (bike, treadmill …); skipped until relaunch or
    /// "Forget" (UC-01 AC4/AC6). Separate from `ignoredIDs`, which Forget does not clear.
    private var unsupportedIDs: Set<UUID> = []
    /// The last unsupported machine dropped; shown while searching until another rower
    /// connects, "Forget" or relaunch.
    private var lastUnsupported: CardiofitMachine?
    /// Time of the last command sent, for the send from the notification handler (Decision 37).
    private var lastSentAt: Duration?

    /// CoreBluetooth callbacks, in the order they arrived.
    private let callbacks = OrderedTasks()

    #if DEBUG
    /// UI tests (`-bluetoothAuth`): this central state is applied instead of creating a
    /// `CBCentralManager`, so no system Bluetooth dialog appears (S09 C11b).
    private var fakeCentralState: CBManagerState?
    #endif

    /// - Parameters:
    ///   - defaultsSuite: `UserDefaults` suite of the remembered rower; `nil` is `.standard`.
    ///   - fakeCentralState: DEBUG only; ignored in Release.
    nonisolated init(defaultsSuite: String? = nil, fakeCentralState: CBManagerState? = nil) {
        self.defaultsSuite = defaultsSuite
        let defaults = UserDefaults.suite(defaultsSuite)
        rememberedID = defaults.string(forKey: Self.rememberedIDKey).flatMap(UUID.init(uuidString:))
        rememberedRowerName = defaults.string(forKey: Self.rememberedNameKey)
        #if DEBUG
        self.fakeCentralState = fakeCentralState
        #endif
        super.init()
    }

    deinit {
        tickTask?.cancel()
    }

    // MARK: - RowerDevice

    func start() {
        guard !isStarted else { return }
        isStarted = true
        Self.logger.info("start")
        tickTask = Task { [weak self] in
            // Deadline-based, so the send cadence does not drift below 1 Hz (NFR-06).
            var deadline = ContinuousClock.now
            while !Task.isCancelled {
                deadline += .seconds(1)
                try? await Task.sleep(until: deadline, clock: .continuous)
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
        #if DEBUG
        if let fakeCentralState {
            applyCentralState(fakeCentralState)
            return
        }
        #endif
        if let central {
            applyCentralState(central.state)
        } else {
            // The delegate reports the initial state, which starts scanning when powered on.
            central = CBCentralManager(delegate: self, queue: RowerActor.queue,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        Self.logger.info("stop")
        tickTask?.cancel()
        tickTask = nil
        stopScan()
        dropPeripheral()
        baseConnection = .searching
        sync()
    }

    func select(_ rower: DiscoveredRower) {
        guard isStarted, let central else { return }
        let found = candidates[rower.id]?.peripheral
            ?? central.retrievePeripherals(withIdentifiers: [rower.id]).first
        guard let found else {
            Self.logger.error("selected rower \(rower.id) not found")
            return
        }
        connect(found, name: rower.name, remember: true)
    }

    func forgetRememberedRower() {
        Self.logger.info("forget remembered rower")
        defaults.removeObject(forKey: Self.rememberedIDKey)
        defaults.removeObject(forKey: Self.rememberedNameKey)
        rememberedID = nil
        rememberedRowerName = nil
        unsupportedIDs = []
        lastUnsupported = nil
        dropPeripheral()
        lastLinkedID = nil
        link.forgetDevice(at: now())
        sync()
        if isStarted, central?.state == .poweredOn {
            startScan()
        }
    }

    func resetTotals() {
        link.resetTotals()
        sync()
    }

    // MARK: - Timer

    /// Runs every second while started: send cadence, watchdog, choice windows, connect retry
    /// and connect timeout.
    private func tick() {
        let at = now()
        if linkUp {
            sendCommand()
            switch link.liveness(at: at) {
            case .ok:
                setConnection(.connected(name: peripheralName))
            case .stale:
                setConnection(.reconnecting(name: peripheralName))
            case .dead:
                // Drop the silent link; `didDisconnectPeripheral` reconnects.
                Self.logger.info("no valid frame for 12 s, dropping the link")
                setLinkDown()
                if let peripheral { central?.cancelPeripheralConnection(peripheral) }
            }
            sync()
        } else if hasLinked, peripheral != nil {
            // Link down after a link: *reconnecting* only once the grace is over (S11c
            // Decision 2); the pending connect from `linkLost` keeps running meanwhile.
            if case .connected = baseConnection,
               link.publishedLiveness(linkUp: false, at: at) == .stale {
                setConnection(.reconnecting(name: peripheralName))
                sync()
            }
            if needsConnect, let peripheral, let central {
                needsConnect = false
                central.connect(peripheral)
            }
        } else if let connectStartedAt, at - connectStartedAt >= Self.connectTimeout,
                  case .connecting = baseConnection {
            Self.logger.info("connect timeout after 15 s, searching again")
            giveUp()
        } else if needsConnect, let peripheral, let central {
            needsConnect = false
            central.connect(peripheral)
        }
        evaluateChoice(at: at)
    }

    // MARK: - Scanning and choosing (UC-01 AC1/AC2)

    private func applyCentralState(_ state: CBManagerState) {
        Self.logger.info("central state \(state.rawValue)")
        switch state {
        case .poweredOn:
            if isStarted, peripheral == nil { startScan() }
        case .poweredOff:
            bluetoothStopped(.bluetoothOff)
        case .unauthorized:
            bluetoothStopped(.unauthorized)
        case .unsupported:
            bluetoothStopped(.unavailable)
        default:
            // .unknown, .resetting: wait for .poweredOn.
            bluetoothStopped(.searching)
        }
    }

    /// Bluetooth is not usable: everything stops until it is powered on again.
    private func bluetoothStopped(_ state: ConnectionState) {
        stopScan()
        dropPeripheral()
        setConnection(state)
        sync()
    }

    private func startScan() {
        guard let central, central.state == .poweredOn else { return }
        candidates = [:]
        loggedOthers = []
        firstRowerSeenAt = nil
        scanStartedAt = now()
        setConnection(.searching)
        Self.logger.info("scan started")
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func stopScan() {
        scanStartedAt = nil
        if let central, central.isScanning {
            central.stopScan()
            Self.logger.info("scan stopped")
        }
    }

    private func discovered(_ peripheral: CBPeripheral, localName: String?, advertisesService: Bool,
                            rssi: Int) {
        guard isStarted, scanStartedAt != nil else { return }
        let id = peripheral.identifier
        guard !ignoredIDs.contains(id), !unsupportedIDs.contains(id) else { return }
        // Every advertisement is checked: a name can arrive later in a scan response, and a
        // cached rejection would delay that rower (UC-01 AC1). The check is cheap (S09 C8).
        let name = localName ?? peripheral.name
        guard advertisesService || Self.isRowerName(localName) || Self.isRowerName(peripheral.name) else {
            if loggedOthers.insert(id).inserted {
                Self.logger.debug("other peripheral: \(name ?? "-", privacy: .public) \(id, privacy: .public)")
            }
            return
        }
        if candidates[id] == nil {
            Self.logger.info("rower found: \(name ?? "-", privacy: .public) \(id, privacy: .public) rssi \(rssi)")
        }
        // 127 means "RSSI not available"; keep the last real value then.
        let knownRSSI = rssi == 127 ? candidates[id]?.rssi ?? rssi : rssi
        let displayName = name ?? String(localized: "Cardiofit", comment: "Fallback name of a rower that advertises no name")
        let at = now()
        candidates[id] = Candidate(peripheral: peripheral, name: displayName, rssi: knownRSSI, lastSeen: at)
        if firstRowerSeenAt == nil { firstRowerSeenAt = at }

        // The remembered rower is connected at once; everything else is decided on the 1 s tick,
        // so the list does not change with every advertisement.
        if id == rememberedID {
            connect(peripheral, name: rememberedRowerName ?? displayName, remember: false)
        }
    }

    /// A Cardiofit rower advertises "Cardiofit" in its name (case-insensitive, any position).
    nonisolated static func isRowerName(_ name: String?) -> Bool {
        name?.range(of: "cardiofit", options: .caseInsensitive) != nil
    }

    /// Applies the choice rules while scanning (S02 Decision 19).
    private func evaluateChoice(at: Duration) {
        guard isStarted, let scanStartedAt else { return }
        candidates = candidates.filter { at - $0.value.lastSeen < Self.candidateTimeout }
        if candidates.isEmpty {
            // All rowers gone: back to searching; the 2 s window starts again with the next one.
            firstRowerSeenAt = nil
            if case .choosing = baseConnection { setConnection(.searching) }
            return
        }
        if case .choosing = baseConnection {
            setConnection(.choosing(choiceList()))
            return
        }
        if rememberedID == nil {
            guard let firstRowerSeenAt, at - firstRowerSeenAt >= Self.firstChoiceWindow else { return }
            if candidates.count == 1, let only = candidates.values.first {
                connect(only.peripheral, name: only.name, remember: true)
            } else {
                setConnection(.choosing(choiceList()))
            }
        } else if at - scanStartedAt >= Self.rememberedChoiceWindow {
            setConnection(.choosing(choiceList()))
        }
    }

    /// Sorted by the shown signal strength, then name and id: a stable order that does not
    /// jump with every small RSSI change while the user is about to tap.
    private func choiceList() -> [DiscoveredRower] {
        func rank(_ signal: SignalStrength) -> Int {
            switch signal {
            case .strong: 0
            case .medium: 1
            case .weak: 2
            }
        }
        return candidates.values
            .map { DiscoveredRower(id: $0.peripheral.identifier, name: $0.name,
                                   signal: SignalStrength(rssi: $0.rssi)) }
            .sorted {
                (rank($0.signal), $0.name, $0.id.uuidString) < (rank($1.signal), $1.name, $1.id.uuidString)
            }
    }

    // MARK: - Connection

    private func connect(_ target: CBPeripheral, name: String, remember: Bool) {
        guard let central else { return }
        stopScan()
        if let peripheral, peripheral.identifier != target.identifier {
            dropPeripheral()
        }
        peripheral = target
        peripheralName = name
        rememberOnLink = remember
        hasLinked = false
        needsConnect = false
        target.delegate = self
        setConnection(.connecting(name: name))
        // The connect timeout covers the whole attempt, including retries after failures.
        connectStartedAt = now()
        central.connect(target)
    }

    /// Cancels the current connection without reconnecting.
    private func dropPeripheral() {
        setLinkDown()
        needsConnect = false
        hasLinked = false
        rememberOnLink = false
        connectStartedAt = nil
        guard let dropped = peripheral else { return }
        // Cleared first, so `didDisconnectPeripheral` does not reconnect.
        peripheral = nil
        dropped.delegate = nil
        if let central, central.state == .poweredOn {
            central.cancelPeripheralConnection(dropped)
        }
    }

    /// Service discovery or subscribing failed: cancel the connection; `didDisconnectPeripheral`
    /// then makes a new pending connect, so the device is never stuck in *connecting*. On the
    /// 3rd failure in a row of a first connect the peripheral is ignored until relaunch
    /// (UC-01 AC7). A peripheral that already had a link is *reconnecting*, which never gives
    /// up (UC-02 AC2), so its failures are not counted.
    private func setupFailed(_ failed: CBPeripheral, _ reason: String) {
        let id = failed.identifier
        let failures = hasLinked ? 0 : (setupFailures[id] ?? 0) + 1
        setupFailures[id] = failures
        guard failures >= Self.maxSetupFailures else {
            Self.logger.error("\(reason, privacy: .public) (failure \(failures)); reconnecting")
            central?.cancelPeripheralConnection(failed)
            return
        }
        Self.logger.error("\(reason, privacy: .public) (failure \(failures)); ignoring \(id, privacy: .public) until relaunch")
        ignoredIDs.insert(id)
        setupFailures[id] = nil
        giveUp()
    }

    /// Gives up the current connection and continues searching (S03 Decision 34a).
    private func giveUp() {
        dropPeripheral() // cancels the connection
        startScan() // state *searching*
        sync()
    }

    private func setLinkDown() {
        linkUp = false
        characteristic = nil
    }

    /// Notifications on `FFF1` are on: the rower is connected (no waiting for data or device info).
    private func linkCameUp(_ peripheral: CBPeripheral, characteristic: CBCharacteristic) {
        self.characteristic = characteristic
        writeType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        linkUp = true
        hasLinked = true
        connectStartedAt = nil
        setupFailures[peripheral.identifier] = nil
        if rememberOnLink {
            rememberOnLink = false
            rememberedID = peripheral.identifier
            rememberedRowerName = peripheralName
            defaults.set(peripheral.identifier.uuidString, forKey: Self.rememberedIDKey)
            defaults.set(peripheralName, forKey: Self.rememberedNameKey)
        }
        let at = now()
        if lastLinkedID == peripheral.identifier {
            link.resetConnection(at: at)
        } else {
            link.forgetDevice(at: at)
        }
        lastLinkedID = peripheral.identifier
        lastUnsupported = nil
        setConnection(.connected(name: peripheralName))
        sendCommand()
        sync()
    }

    private func linkLost(_ lost: CBPeripheral) {
        guard lost == peripheral, isStarted, let central else { return }
        setLinkDown()
        // After a link, a disconnect stays *connected* during the grace (S11c Decision 2);
        // `tick()` publishes *reconnecting* when it runs out. A first connect stays *connecting*.
        if !hasLinked {
            setConnection(.connecting(name: peripheralName))
        } else if link.publishedLiveness(linkUp: false, at: now()) == .stale {
            setConnection(.reconnecting(name: peripheralName))
        }
        // Pending connection: no scan, no timeout. `desired` is kept.
        central.connect(lost)
        sync()
    }

    private func sendCommand() {
        // No command ever reaches a machine known not to be a rower (S11 Decision 6).
        guard linkUp, link.unsupportedMachine == nil, let peripheral, let characteristic else { return }
        let at = now()
        let command = link.nextCommand(for: desired, at: at)
        peripheral.writeValue(Data(command.bytes), for: characteristic, type: writeType)
        lastSentAt = at
    }

    private func received(_ bytes: [UInt8]) {
        guard linkUp else { return }
        let at = now()
        link.receive(bytes, at: at)
        // Checked before anything is sent: a bike or treadmill gets no further command.
        if let machine = link.unsupportedMachine {
            dropUnsupported(machine)
            return
        }
        // In the background the tick task may be suspended while notifications still arrive;
        // sending from here keeps the command cadence at >= 1 Hz (S03 Decision 37, U4).
        if let lastSentAt, at - lastSentAt >= .seconds(1) {
            sendCommand()
        }
        if case .reconnecting = baseConnection, link.liveness(at: at) == .ok {
            setConnection(.connected(name: peripheralName))
        }
        sync()
    }

    /// The console is another Cardiofit machine (UC-01 AC4): disconnect without a further
    /// command, never remember it, skip it until relaunch or Forget, and search on.
    private func dropUnsupported(_ machine: CardiofitMachine) {
        guard let dropped = peripheral else { return }
        let id = dropped.identifier
        Self.logger.info("unsupported machine \(String(describing: machine), privacy: .public) \(id, privacy: .public); disconnecting")
        dropPeripheral() // link down first, then the connection is cancelled
        lastUnsupported = machine
        setConnection(.searching)
        unsupportedIDs.insert(id)
        if rememberedID == id {
            rememberedID = nil
            rememberedRowerName = nil
            defaults.removeObject(forKey: Self.rememberedIDKey)
            defaults.removeObject(forKey: Self.rememberedNameKey)
        }
        lastLinkedID = nil
        // Its device info is not published (and its unsupported flag is cleared for the next rower).
        link.forgetDevice(at: now())
        startScan()
        sync()
    }

    // MARK: - Helpers

    private func now() -> Duration {
        origin.duration(to: .now)
    }

    private func setConnection(_ state: ConnectionState) {
        guard state != baseConnection else { return }
        if case .choosing = state, case .choosing = baseConnection {
            // List updates are not worth a log line.
        } else {
            Self.logger.info("connection: \(String(describing: state), privacy: .public)")
        }
        baseConnection = state
        onChange?()
    }

    private func sync() {
        deviceInfo = link.deviceInfo
        reading = link.reading
        lastCommand = link.lastCommand?.bytes
        frameLog = link.frameLog
        onChange?()
    }

    /// Runs a CoreBluetooth callback on `RowerActor`, after the earlier ones.
    nonisolated private func enter(_ operation: @escaping @RowerActor @Sendable () -> Void) {
        callbacks.send(operation)
    }
}

// MARK: - CBCentralManagerDelegate

extension BLERower: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        enter { [self] in applyCentralState(state) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let advertisesService = services.contains { $0.uuidString == "FFF0" }
        let rssi = RSSI.intValue
        enter { [self] in
            discovered(peripheral, localName: localName, advertisesService: advertisesService, rssi: rssi)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        enter { [self] in
            guard peripheral == self.peripheral else { return }
            Self.logger.info("connected, discovering services")
            peripheral.discoverServices([Self.serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                                    error: (any Error)?) {
        let message = error?.localizedDescription ?? "-"
        enter { [self] in
            guard peripheral == self.peripheral else { return }
            Self.logger.error("connect failed: \(message, privacy: .public); retrying")
            needsConnect = true
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: (any Error)?) {
        let message = error?.localizedDescription ?? "-"
        enter { [self] in
            guard peripheral == self.peripheral else { return }
            Self.logger.info("disconnected: \(message, privacy: .public); reconnecting")
            linkLost(peripheral)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension BLERower: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        enter { [self] in
            guard peripheral == self.peripheral else { return }
            guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
                setupFailed(peripheral, "service FFF0 not found")
                return
            }
            peripheral.discoverCharacteristics([Self.characteristicUUID], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didDiscoverCharacteristicsFor service: CBService,
                                error: (any Error)?) {
        enter { [self] in
            guard peripheral == self.peripheral else { return }
            guard let characteristic = service.characteristics?
                .first(where: { $0.uuid == Self.characteristicUUID }) else {
                setupFailed(peripheral, "characteristic FFF1 not found")
                return
            }
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateNotificationStateFor characteristic: CBCharacteristic,
                                error: (any Error)?) {
        let message = error?.localizedDescription
        enter { [self] in
            guard peripheral == self.peripheral, characteristic.uuid == Self.characteristicUUID else { return }
            guard message == nil, characteristic.isNotifying else {
                setupFailed(peripheral, "notifications not enabled: \(message ?? "-")")
                return
            }
            Self.logger.info("notifications on")
            linkCameUp(peripheral, characteristic: characteristic)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateValueFor characteristic: CBCharacteristic,
                                error: (any Error)?) {
        guard error == nil, let value = characteristic.value else { return }
        let bytes = [UInt8](value)
        enter { [self] in
            guard peripheral == self.peripheral, characteristic.uuid == Self.characteristicUUID else { return }
            received(bytes)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didWriteValueFor characteristic: CBCharacteristic,
                                error: (any Error)?) {
        guard let error else { return }
        let message = error.localizedDescription
        Self.logger.error("write failed: \(message, privacy: .public)")
    }
}
