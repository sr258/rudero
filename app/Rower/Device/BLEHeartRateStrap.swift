// CoreBluetooth types are not Sendable. The manager uses `RowerActor.queue`, the executor of
// `RowerActor`: callbacks arrive on that queue and enter the actor in order through
// `callbacks`, so CoreBluetooth objects are only ever touched on that one queue.
@preconcurrency import CoreBluetooth
import Foundation
import os
import RowerKit

/// A standard Bluetooth LE heart rate strap (service `180D`, measurement `2A37`; UC-03,
/// S05 Decision 9).
///
/// Uses its own `CBCentralManager`, independent of `BLERower`. While started, it keeps a
/// pending connection to the remembered strap and reconnects after every drop (no timeout).
/// Scanning runs only while the picker is open (`startScan()` / `stopScan()`). A value older
/// than 5 s counts as missing (`StrapHeartRate`); a 1 s timer re-publishes `heartRate`.
/// Runs on `RowerActor`, off the main thread (NFR-24).
@RowerActor
final class BLEHeartRateStrap: NSObject, HeartRateSensor {
    private(set) var state: StrapState { didSet { onChange?() } }
    private(set) var heartRate: Int? { didSet { onChange?() } }
    private(set) var rememberedID: UUID? { didSet { onChange?() } }
    private(set) var rememberedName: String? { didSet { onChange?() } }
    private(set) var discovered: [DiscoveredStrap] = [] { didSet { onChange?() } }
    var onChange: (@RowerActor () -> Void)?

    private static let serviceUUID = CBUUID(string: "180D")
    private static let measurementUUID = CBUUID(string: "2A37")
    nonisolated private static let rememberedIDKey = "rememberedStrapID"
    nonisolated private static let rememberedNameKey = "rememberedStrapName"
    /// A strap not seen for this long is dropped from the scan list.
    private static let candidateTimeout: Duration = .seconds(10)
    nonisolated private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "de.rettig.rower",
                                                   category: "Strap")

    private struct Candidate {
        var peripheral: CBPeripheral
        var name: String
        var rssi: Int
        /// Connected to the system (found via `retrieveConnectedPeripherals`, no advertisement).
        var connected: Bool
        var lastSeen: Duration
    }

    private let defaultsSuite: String?
    /// Opened on first use on `RowerActor` (`UserDefaults` is not `Sendable`).
    private lazy var defaults = UserDefaults.suite(defaultsSuite)
    private var central: CBCentralManager?
    private let origin = ContinuousClock.now
    private var tickTask: Task<Void, Never>?
    private var isStarted = false
    /// The picker is open.
    private var scanWanted = false
    /// The system did not return the remembered strap (`retrievePeripherals` empty, e.g. after
    /// a Bluetooth reset); scanning until it advertises.
    private var searchingRemembered = false
    private var candidates: [UUID: Candidate] = [:]
    /// The remembered strap's peripheral while started.
    private var peripheral: CBPeripheral?
    /// Notifications on `2A37` are on.
    private var linkUp = false
    /// The pending connect failed; retry on the next tick.
    private var needsConnect = false
    private var value = StrapHeartRate()

    /// CoreBluetooth callbacks, in the order they arrived.
    private let callbacks = OrderedTasks()

    #if DEBUG
    /// UI tests (`-bluetoothAuth`): no `CBCentralManager` is ever created, so no system Bluetooth
    /// dialog appears; the strap stays without a link (S09 C11b).
    private var isFake = false
    #endif

    /// - Parameters:
    ///   - defaultsSuite: `UserDefaults` suite of the remembered strap; `nil` is `.standard`.
    ///   - fake: DEBUG only; ignored in Release.
    nonisolated init(defaultsSuite: String? = nil, fake: Bool = false) {
        self.defaultsSuite = defaultsSuite
        let defaults = UserDefaults.suite(defaultsSuite)
        #if DEBUG
        isFake = fake
        #endif
        let id = defaults.string(forKey: Self.rememberedIDKey).flatMap(UUID.init(uuidString:))
        rememberedID = id
        rememberedName = defaults.string(forKey: Self.rememberedNameKey)
        state = id == nil ? .none : .connecting
        super.init()
    }

    deinit {
        tickTask?.cancel()
    }

    /// Name shown for a strap that advertises none.
    nonisolated static var fallbackName: String {
        String(localized: "Heart rate sensor", comment: "Name of a heart rate strap that advertises no name")
    }

    // MARK: - HeartRateSensor

    func start() {
        guard !isStarted else { return }
        isStarted = true
        Self.logger.info("start")
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
        if let central {
            applyCentralState(central.state)
        } else {
            makeCentral()
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        Self.logger.info("stop")
        tickTask?.cancel()
        tickTask = nil
        searchingRemembered = false
        endScan()
        dropPeripheral()
        updateState()
    }

    func startScan() {
        scanWanted = true
        candidates = [:]
        discovered = []
        if let central {
            beginScan(central)
        } else {
            // Opening the picker before the strap was started (e.g. Bluetooth not allowed yet)
            // creates the manager; the delegate's first state starts the scan.
            makeCentral()
        }
    }

    func stopScan() {
        scanWanted = false
        endScan()
        candidates = [:]
        discovered = []
    }

    func select(_ strap: DiscoveredStrap) {
        guard let central else { return }
        let found = candidates[strap.id]?.peripheral
            ?? central.retrievePeripherals(withIdentifiers: [strap.id]).first
        guard let found else {
            Self.logger.error("selected strap \(strap.id) not found")
            return
        }
        Self.logger.info("strap selected: \(strap.name, privacy: .public) \(strap.id, privacy: .public)")
        stopScan()
        // Selecting the strap that is already connecting or connected keeps its link.
        let isCurrent = peripheral?.identifier == found.identifier
        if !isCurrent { dropPeripheral() }
        rememberedID = found.identifier
        rememberedName = strap.name
        defaults.set(found.identifier.uuidString, forKey: Self.rememberedIDKey)
        defaults.set(strap.name, forKey: Self.rememberedNameKey)
        if !isCurrent, isStarted, central.state == .poweredOn { connect(found) }
        updateState()
    }

    func forget() {
        Self.logger.info("forget strap")
        searchingRemembered = false
        if !scanWanted { endScan() }
        dropPeripheral()
        defaults.removeObject(forKey: Self.rememberedIDKey)
        defaults.removeObject(forKey: Self.rememberedNameKey)
        rememberedID = nil
        rememberedName = nil
        updateState()
    }

    // MARK: - Timer

    /// Every second while started: stale rule, connect retry, scan list.
    private func tick() {
        publishHeartRate()
        if needsConnect, let peripheral, let central, central.state == .poweredOn {
            needsConnect = false
            central.connect(peripheral)
        }
        if scanWanted, let central, central.state == .poweredOn {
            addConnectedPeripherals(central)
            publishList()
        }
    }

    // MARK: - Central

    private func makeCentral() {
        #if DEBUG
        if isFake { return }
        #endif
        // The delegate reports the initial state.
        central = CBCentralManager(delegate: self, queue: RowerActor.queue,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    private func applyCentralState(_ cbState: CBManagerState) {
        Self.logger.info("central state \(cbState.rawValue)")
        guard let central else { return }
        if cbState == .poweredOn {
            if isStarted { connectRemembered(central) }
            if scanWanted { beginScan(central) }
        } else {
            // Bluetooth not usable: drop everything until it is powered on again.
            searchingRemembered = false
            endScan()
            dropPeripheral()
        }
        updateState()
    }

    private func connectRemembered(_ central: CBCentralManager) {
        guard peripheral == nil, let rememberedID else { return }
        guard let found = central.retrievePeripherals(withIdentifiers: [rememberedID]).first else {
            Self.logger.error("remembered strap \(rememberedID, privacy: .public) not known to the system; scanning")
            searchingRemembered = true
            beginScan(central)
            return
        }
        connect(found)
    }

    private func connect(_ target: CBPeripheral) {
        guard let central else { return }
        peripheral = target
        linkUp = false
        needsConnect = false
        if searchingRemembered {
            searchingRemembered = false
            if !scanWanted { endScan() }
        }
        target.delegate = self
        // Pending connection: no timeout, completes when the strap is in range.
        central.connect(target)
        updateState()
    }

    /// Cancels the connection without reconnecting.
    private func dropPeripheral() {
        linkUp = false
        needsConnect = false
        value.received(nil, at: now())
        publishHeartRate()
        guard let dropped = peripheral else { return }
        // Cleared first, so `didDisconnectPeripheral` does not reconnect.
        peripheral = nil
        dropped.delegate = nil
        if let central, central.state == .poweredOn {
            central.cancelPeripheralConnection(dropped)
        }
    }

    private func linkLost(_ lost: CBPeripheral) {
        guard lost == peripheral else { return }
        linkUp = false
        value.received(nil, at: now())
        publishHeartRate()
        if isStarted, let central, central.state == .poweredOn {
            central.connect(lost)
        }
        updateState()
    }

    /// Setup of the strap failed: cancel; `didDisconnectPeripheral` connects again.
    private func setupFailed(_ failed: CBPeripheral, _ reason: String) {
        Self.logger.error("\(reason, privacy: .public); reconnecting")
        central?.cancelPeripheralConnection(failed)
    }

    private func received(_ bytes: [UInt8]) {
        guard linkUp else { return }
        value.received(HeartRateMeasurement.parse(bytes), at: now())
        publishHeartRate()
    }

    // MARK: - Scanning

    private func beginScan(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        if !central.isScanning {
            Self.logger.info("scan started")
            // Duplicates on, so the signal strength follows the strap.
            central.scanForPeripherals(withServices: [Self.serviceUUID],
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
        if scanWanted {
            addConnectedPeripherals(central)
            publishList()
        }
    }

    /// Stops scanning unless the remembered strap is still being searched for.
    private func endScan() {
        if !searchingRemembered, let central, central.isScanning {
            central.stopScan()
            Self.logger.info("scan stopped")
        }
    }

    /// Straps already connected to the system do not advertise; they are listed too (UC-03 AC1).
    private func addConnectedPeripherals(_ central: CBCentralManager) {
        let at = now()
        for found in central.retrieveConnectedPeripherals(withServices: [Self.serviceUUID]) {
            let id = found.identifier
            let name = found.name ?? candidates[id]?.name ?? Self.fallbackName
            // No RSSI without an advertisement: listed as connected instead of a signal.
            let rssi = candidates[id]?.rssi ?? 127
            candidates[id] = Candidate(peripheral: found, name: name, rssi: rssi, connected: true, lastSeen: at)
        }
    }

    private func discoveredPeripheral(_ found: CBPeripheral, localName: String?, rssi: Int) {
        if searchingRemembered, isStarted, peripheral == nil, found.identifier == rememberedID {
            Self.logger.info("remembered strap found by scan")
            connect(found)
        }
        guard scanWanted else { return }
        let id = found.identifier
        let isNew = candidates[id] == nil
        let name = localName ?? found.name ?? candidates[id]?.name ?? Self.fallbackName
        // 127 means "RSSI not available"; keep the last real value then.
        let knownRSSI = rssi == 127 ? candidates[id]?.rssi ?? rssi : rssi
        // Advertising again; the next tick marks it connected if it still is.
        candidates[id] = Candidate(peripheral: found, name: name, rssi: knownRSSI, connected: false,
                                   lastSeen: now())
        // New straps appear at once; signal changes are published on the 1 s tick, so the list
        // does not change with every advertisement.
        if isNew {
            Self.logger.info("strap found: \(name, privacy: .public) \(id, privacy: .public) rssi \(rssi)")
            publishList()
        }
    }

    /// Connected straps first, then by signal strength, then name and id (stable while the user
    /// is about to tap).
    private func publishList() {
        func rank(_ signal: SignalStrength?) -> Int {
            switch signal {
            case nil: 0
            case .strong?: 1
            case .medium?: 2
            case .weak?: 3
            }
        }
        let at = now()
        candidates = candidates.filter { at - $0.value.lastSeen < Self.candidateTimeout }
        let list = candidates.values
            .map { DiscoveredStrap(id: $0.peripheral.identifier, name: $0.name,
                                   signal: $0.connected ? nil : SignalStrength(rssi: $0.rssi)) }
            .sorted {
                (rank($0.signal), $0.name, $0.id.uuidString) < (rank($1.signal), $1.name, $1.id.uuidString)
            }
        if list != discovered { discovered = list }
    }

    // MARK: - Helpers

    private func now() -> Duration {
        origin.duration(to: .now)
    }

    private func publishHeartRate() {
        let current = value.value(at: now())
        if current != heartRate { heartRate = current }
    }

    private func updateState() {
        let next: StrapState
        switch central?.state {
        case .poweredOff?: next = .bluetoothOff
        case .unauthorized?: next = .unauthorized
        case .unsupported?: next = .unavailable
        default:
            if rememberedID == nil {
                next = .none
            } else {
                next = linkUp ? .connected : .connecting
            }
        }
        guard next != state else { return }
        Self.logger.info("state: \(String(describing: next), privacy: .public)")
        state = next
    }
}

extension BLEHeartRateStrap {
    /// Runs a CoreBluetooth callback on `RowerActor`, after the earlier ones.
    nonisolated private func enter(_ operation: @escaping @RowerActor @Sendable () -> Void) {
        callbacks.send(operation)
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEHeartRateStrap: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        enter { [self] in applyCentralState(state) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let rssi = RSSI.intValue
        enter { [self] in
            discoveredPeripheral(peripheral, localName: localName, rssi: rssi)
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

extension BLEHeartRateStrap: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        enter { [self] in
            guard peripheral == self.peripheral else { return }
            guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
                setupFailed(peripheral, "service 180D not found")
                return
            }
            peripheral.discoverCharacteristics([Self.measurementUUID], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didDiscoverCharacteristicsFor service: CBService,
                                error: (any Error)?) {
        enter { [self] in
            guard peripheral == self.peripheral else { return }
            guard let characteristic = service.characteristics?
                .first(where: { $0.uuid == Self.measurementUUID }) else {
                setupFailed(peripheral, "characteristic 2A37 not found")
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
            guard peripheral == self.peripheral, characteristic.uuid == Self.measurementUUID else { return }
            guard message == nil, characteristic.isNotifying else {
                setupFailed(peripheral, "notifications not enabled: \(message ?? "-")")
                return
            }
            Self.logger.info("notifications on")
            linkUp = true
            updateState()
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateValueFor characteristic: CBCharacteristic,
                                error: (any Error)?) {
        guard error == nil, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        enter { [self] in
            guard peripheral == self.peripheral, characteristic.uuid == Self.measurementUUID else { return }
            received(bytes)
        }
    }
}
