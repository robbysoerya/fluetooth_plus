import CoreBluetooth
import Flutter
import Foundation

final class FluetoothManager: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private final class WriteOperation {
        let data: Data
        let requestedChunkSize: Int?
        let chunkDelayMs: Int
        let result: MainThreadFlutterResult

        init(
            data: Data,
            requestedChunkSize: Int?,
            chunkDelayMs: Int,
            result: MainThreadFlutterResult
        ) {
            self.data = data
            self.requestedChunkSize = requestedChunkSize
            self.chunkDelayMs = chunkDelayMs
            self.result = result
        }
    }

    private final class ActiveWrite {
        let chunker: DataChunker
        let characteristic: CBCharacteristic
        let writeType: CBCharacteristicWriteType
        let chunkDelayMs: Int
        let result: MainThreadFlutterResult

        init(
            chunker: DataChunker,
            characteristic: CBCharacteristic,
            writeType: CBCharacteristicWriteType,
            chunkDelayMs: Int,
            result: MainThreadFlutterResult
        ) {
            self.chunker = chunker
            self.characteristic = characteristic
            self.writeType = writeType
            self.chunkDelayMs = chunkDelayMs
            self.result = result
        }
    }

    private final class PeripheralSession {
        let peripheral: CBPeripheral
        var writableCharacteristic: CBCharacteristic?
        var pendingServiceCount: Int = 0
        var connectCallbacks: [MainThreadFlutterResult] = []
        var connectTimeoutItem: DispatchWorkItem?
        var disconnectCallbacks: [MainThreadFlutterResult] = []
        var writeQueue: [WriteOperation] = []
        var activeWrite: ActiveWrite?

        init(peripheral: CBPeripheral) {
            self.peripheral = peripheral
        }

        var isReadyForWrites: Bool {
            peripheral.state == .connected && writableCharacteristic != nil
        }
    }

    private let cbQueue = DispatchQueue(
        label: "dev.robbysoerya.fluetooth_plus.corebluetooth",
        qos: .userInitiated
    )

    private let onEvent: ([String: Any?]) -> Void
    private var centralManager: CBCentralManager?

    // All properties below are accessed exclusively on `cbQueue`.
    private var stateWaiters: [(CBManagerState) -> Void] = []
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var sessions: [UUID: PeripheralSession] = [:]
    private var activeScanResults: [MainThreadFlutterResult] = []
    private var scanStopWorkItem: DispatchWorkItem?

    init(onEvent: @escaping ([String: Any?]) -> Void) {
        self.onEvent = onEvent
        super.init()
    }

    // MARK: - Public API (Thread-safe entry points)

    func checkIsAvailable(result: MainThreadFlutterResult) {
        cbQueue.async { [weak self] in
            guard let self = self else { return }
            self.whenCentralStateKnown { state in
                result.success(state == .poweredOn)
            }
        }
    }

    func hasPermissions(result: MainThreadFlutterResult) {
        cbQueue.async { [weak self] in
            guard let self = self else { return }
            let auth = self.currentAuthorization()
            result.success(auth == .allowedAlways)
        }
    }

    func requestPermissions(result: MainThreadFlutterResult) {
        cbQueue.async { [weak self] in
            guard let self = self else { return }
            let auth = self.currentAuthorization()
            switch auth {
            case .allowedAlways:
                result.success(true)
            case .denied, .restricted:
                result.success(false)
            case .notDetermined:
                // Initializing CBCentralManager triggers the system Bluetooth permission dialog.
                self.whenCentralStateKnown { [weak self] _ in
                    guard let self = self else {
                        result.success(false)
                        return
                    }
                    result.success(self.currentAuthorization() == .allowedAlways)
                }
            @unknown default:
                result.success(false)
            }
        }
    }

    func getAvailableDevices(scanDurationMs: Int, result: MainThreadFlutterResult) {
        cbQueue.async { [weak self] in
            guard let self = self else { return }
            self.whenCentralStateKnown { [weak self] state in
                guard let self = self, let manager = self.centralManager else {
                    result.success([[String: String]]())
                    return
                }
                if state == .unauthorized {
                    result.error(
                        .permissionDenied,
                        message: "Bluetooth permission is denied on this iOS device."
                    )
                    return
                }
                guard state == .poweredOn else {
                    result.success([[String: String]]())
                    return
                }

                // Seed discovered map with currently connected devices.
                var freshDiscovered: [UUID: CBPeripheral] = [:]
                for (uuid, session) in self.sessions where session.peripheral.state == .connected {
                    freshDiscovered[uuid] = session.peripheral
                }
                self.discoveredPeripherals = freshDiscovered
                self.activeScanResults.append(result)

                manager.scanForPeripherals(
                    withServices: nil,
                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
                )

                self.scanStopWorkItem?.cancel()
                let durationSeconds = max(0.1, Double(scanDurationMs) / 1000.0)
                let stopItem = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    self.centralManager?.stopScan()
                    let devices = self.discoveredPeripherals.values
                        .sorted { ($0.name ?? "") < ($1.name ?? "") }
                        .map { $0.toDeviceMap() }
                    let callbacks = self.activeScanResults
                    self.activeScanResults.removeAll()
                    callbacks.forEach { $0.success(devices) }
                }
                self.scanStopWorkItem = stopItem
                self.cbQueue.asyncAfter(deadline: .now() + durationSeconds, execute: stopItem)
            }
        }
    }

    func connect(uuidString: String, timeoutMs: Int, result: MainThreadFlutterResult) {
        guard let uuid = UUID(uuidString: uuidString) else {
            result.error(
                .invalidArgument,
                message: "Invalid peripheral UUID string: \(uuidString)"
            )
            return
        }

        cbQueue.async { [weak self] in
            guard let self = self else { return }
            self.whenCentralStateKnown { [weak self] state in
                guard let self = self, let manager = self.centralManager else {
                    result.error(.unavailable, message: "CoreBluetooth manager is unavailable.")
                    return
                }
                if state == .unauthorized {
                    result.error(
                        .permissionDenied,
                        message: "Bluetooth permission is denied."
                    )
                    return
                }
                guard state == .poweredOn else {
                    result.error(
                        .unavailable,
                        message: "Bluetooth is not powered on (state: \(self.mapAdapterState(state)))."
                    )
                    return
                }

                if let existing = self.sessions[uuid], existing.isReadyForWrites {
                    result.success(existing.peripheral.toDeviceMap())
                    return
                }

                let targetPeripheral: CBPeripheral? =
                    self.sessions[uuid]?.peripheral
                    ?? self.discoveredPeripherals[uuid]
                    ?? manager.retrievePeripherals(withIdentifiers: [uuid]).first

                guard let peripheral = targetPeripheral else {
                    result.error(
                        .deviceNotFound,
                        message: "Peripheral not found for UUID \(uuidString)."
                    )
                    return
                }

                self.discoveredPeripherals[uuid] = peripheral

                let session = self.sessions[uuid] ?? PeripheralSession(peripheral: peripheral)
                self.sessions[uuid] = session
                session.connectCallbacks.append(result)

                // If a connection attempt is already in flight, piggyback on its completion.
                if session.connectCallbacks.count > 1 {
                    return
                }

                self.emitConnectionEvent(
                    deviceMap: peripheral.toDeviceMap(),
                    state: "connecting",
                    error: nil
                )

                let timeoutSeconds = max(1.0, Double(timeoutMs) / 1000.0)
                let timeoutWork = DispatchWorkItem { [weak self] in
                    guard let self = self, let timedOutSession = self.sessions[uuid] else { return }
                    guard !timedOutSession.isReadyForWrites else { return }
                    let callbacks = timedOutSession.connectCallbacks
                    timedOutSession.connectCallbacks.removeAll()
                    timedOutSession.connectTimeoutItem = nil
                    self.sessions.removeValue(forKey: uuid)
                    self.centralManager?.cancelPeripheralConnection(peripheral)
                    self.emitConnectionEvent(
                        deviceMap: peripheral.toDeviceMap(),
                        state: "disconnected",
                        error: "Connection timed out"
                    )
                    callbacks.forEach {
                        $0.error(
                            .timeout,
                            message: "Timed out connecting to \(uuidString) after \(timeoutMs)ms."
                        )
                    }
                }
                session.connectTimeoutItem = timeoutWork
                self.cbQueue.asyncAfter(deadline: .now() + timeoutSeconds, execute: timeoutWork)

                peripheral.delegate = self
                manager.connect(peripheral, options: nil)
            }
        }
    }

    func isConnected(uuidString: String, result: MainThreadFlutterResult) {
        guard let uuid = UUID(uuidString: uuidString) else {
            result.success(false)
            return
        }
        cbQueue.async { [weak self] in
            guard let self = self else {
                result.success(false)
                return
            }
            let connected = self.sessions[uuid]?.isReadyForWrites == true
            result.success(connected)
        }
    }

    func getConnectedDevices(result: MainThreadFlutterResult) {
        cbQueue.async { [weak self] in
            guard let self = self else {
                result.success([[String: String]]())
                return
            }
            let connected = self.sessions.values
                .filter { $0.isReadyForWrites }
                .map { $0.peripheral.toDeviceMap() }
            result.success(connected)
        }
    }

    func sendBytes(
        _ data: Data,
        uuidString: String,
        chunkSize: Int?,
        chunkDelayMs: Int,
        result: MainThreadFlutterResult
    ) {
        guard let uuid = UUID(uuidString: uuidString) else {
            result.error(
                .invalidArgument,
                message: "Invalid peripheral UUID string: \(uuidString)"
            )
            return
        }
        if data.isEmpty {
            result.success(true)
            return
        }

        cbQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.centralManager?.state == .poweredOn else {
                result.error(.unavailable, message: "Bluetooth is not powered on.")
                return
            }
            guard let session = self.sessions[uuid],
                  session.peripheral.state == .connected
            else {
                result.error(.notConnected, message: "Device \(uuidString) is not connected.")
                return
            }
            guard session.writableCharacteristic != nil else {
                result.error(
                    .discoveryError,
                    message: "No writable BLE characteristic available for \(uuidString)."
                )
                return
            }

            let op = WriteOperation(
                data: data,
                requestedChunkSize: chunkSize,
                chunkDelayMs: max(0, chunkDelayMs),
                result: result
            )
            session.writeQueue.append(op)
            self.pumpNextWriteIfIdle(for: uuid)
        }
    }

    func disconnectDevice(uuidString: String, result: MainThreadFlutterResult) {
        guard let uuid = UUID(uuidString: uuidString) else {
            result.error(
                .invalidArgument,
                message: "Invalid peripheral UUID string: \(uuidString)"
            )
            return
        }

        cbQueue.async { [weak self] in
            guard let self = self else {
                result.success(true)
                return
            }
            guard let session = self.sessions[uuid],
                  session.peripheral.state == .connected || session.peripheral.state == .connecting
            else {
                self.sessions.removeValue(forKey: uuid)
                result.success(true)
                return
            }

            session.disconnectCallbacks.append(result)
            self.failPendingOperations(
                in: session,
                code: .notConnected,
                message: "Connection closed by user."
            )
            self.centralManager?.cancelPeripheralConnection(session.peripheral)
        }
    }

    func disconnectAll(result: MainThreadFlutterResult) {
        cbQueue.async { [weak self] in
            guard let self = self else {
                result.success(true)
                return
            }
            let activeSessions = self.sessions.values.filter {
                $0.peripheral.state == .connected || $0.peripheral.state == .connecting
            }
            if activeSessions.isEmpty {
                self.sessions.removeAll()
                result.success(true)
                return
            }

            let group = DispatchGroup()
            for session in activeSessions {
                group.enter()
                let perDeviceCallback = MainThreadFlutterResult { _ in
                    group.leave()
                }
                session.disconnectCallbacks.append(perDeviceCallback)
                self.failPendingOperations(
                    in: session,
                    code: .notConnected,
                    message: "Disconnected all devices."
                )
                self.centralManager?.cancelPeripheralConnection(session.peripheral)
            }

            group.notify(queue: .main) {
                result.success(true)
            }
        }
    }

    func dispose() {
        cbQueue.async { [weak self] in
            guard let self = self else { return }
            self.scanStopWorkItem?.cancel()
            self.scanStopWorkItem = nil
            self.centralManager?.stopScan()
            for (_, session) in self.sessions {
                session.connectTimeoutItem?.cancel()
                self.failPendingOperations(
                    in: session,
                    code: .unavailable,
                    message: "Plugin disposed."
                )
                self.centralManager?.cancelPeripheralConnection(session.peripheral)
            }
            self.sessions.removeAll()
            self.discoveredPeripherals.removeAll()
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        emitAdapterEvent(state: mapAdapterState(state))

        if state != .unknown {
            let waiters = stateWaiters
            stateWaiters.removeAll()
            waiters.forEach { $0(state) }
        }

        switch state {
        case .poweredOff, .resetting, .unauthorized, .unsupported:
            scanStopWorkItem?.cancel()
            scanStopWorkItem = nil
            let scanCallbacks = activeScanResults
            activeScanResults.removeAll()
            scanCallbacks.forEach { $0.success([[String: String]]()) }

            let currentSessions = sessions
            sessions.removeAll()
            for (_, session) in currentSessions {
                session.connectTimeoutItem?.cancel()
                failPendingOperations(
                    in: session,
                    code: .unavailable,
                    message: "Bluetooth state changed to \(mapAdapterState(state))."
                )
                let dcCallbacks = session.disconnectCallbacks
                session.disconnectCallbacks.removeAll()
                dcCallbacks.forEach { $0.success(true) }
                emitConnectionEvent(
                    deviceMap: session.peripheral.toDeviceMap(),
                    state: "disconnected",
                    error: "Bluetooth \(mapAdapterState(state))"
                )
            }
        default:
            break
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        discoveredPeripherals[peripheral.identifier] = peripheral
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard let session = sessions[peripheral.identifier] else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.delegate = self
        peripheral.discoverServices(nil)
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        guard let session = sessions.removeValue(forKey: peripheral.identifier) else {
            return
        }
        session.connectTimeoutItem?.cancel()
        let message = error?.localizedDescription ?? "Failed to connect to peripheral."
        let callbacks = session.connectCallbacks
        session.connectCallbacks.removeAll()
        callbacks.forEach {
            $0.error(.connectError, message: message)
        }
        emitConnectionEvent(
            deviceMap: peripheral.toDeviceMap(),
            state: "disconnected",
            error: message
        )
    }

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        let session = sessions.removeValue(forKey: peripheral.identifier)
        session?.connectTimeoutItem?.cancel()

        let errorMessage = error?.localizedDescription
        if let session = session {
            failPendingOperations(
                in: session,
                code: .notConnected,
                message: errorMessage ?? "Peripheral disconnected."
            )
            let dcCallbacks = session.disconnectCallbacks
            session.disconnectCallbacks.removeAll()
            dcCallbacks.forEach { $0.success(true) }
        }

        emitConnectionEvent(
            deviceMap: peripheral.toDeviceMap(),
            state: "disconnected",
            error: errorMessage
        )
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let session = sessions[peripheral.identifier] else { return }

        if let error = error {
            completeConnectWithDiscoveryFailure(
                uuid: peripheral.identifier,
                session: session,
                message: "Service discovery failed: \(error.localizedDescription)"
            )
            return
        }

        let services = peripheral.services ?? []
        if services.isEmpty {
            completeConnectWithDiscoveryFailure(
                uuid: peripheral.identifier,
                session: session,
                message: "No GATT services exposed by peripheral."
            )
            return
        }

        // Discover characteristics across all primary services (falling back to all services if none marked primary).
        let targetServices = services.filter { $0.isPrimary }
        let servicesToInspect = targetServices.isEmpty ? services : targetServices
        session.pendingServiceCount = servicesToInspect.count

        for service in servicesToInspect {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard let session = sessions[peripheral.identifier] else { return }
        session.pendingServiceCount = max(0, session.pendingServiceCount - 1)

        if error == nil, let characteristics = service.characteristics {
            // Prefer `.write` (with response) over `.writeWithoutResponse` if none selected yet.
            for characteristic in characteristics {
                let props = characteristic.properties
                if props.contains(.write) {
                    session.writableCharacteristic = characteristic
                    break
                } else if props.contains(.writeWithoutResponse) && session.writableCharacteristic == nil {
                    session.writableCharacteristic = characteristic
                }
            }
        }

        // Resolve immediately once a `.write` characteristic is found, or after all services finish scanning.
        let foundPreferredWrite = session.writableCharacteristic?.properties.contains(.write) == true
        if foundPreferredWrite || session.pendingServiceCount == 0 {
            guard !session.connectCallbacks.isEmpty else { return }
            session.connectTimeoutItem?.cancel()
            session.connectTimeoutItem = nil

            if session.writableCharacteristic != nil {
                let deviceMap = peripheral.toDeviceMap()
                let callbacks = session.connectCallbacks
                session.connectCallbacks.removeAll()
                emitConnectionEvent(deviceMap: deviceMap, state: "connected", error: nil)
                callbacks.forEach { $0.success(deviceMap) }
            } else {
                completeConnectWithDiscoveryFailure(
                    uuid: peripheral.identifier,
                    session: session,
                    message: "Peripheral does not expose any writable BLE characteristic."
                )
            }
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard let session = sessions[peripheral.identifier],
              let active = session.activeWrite,
              active.writeType == .withResponse
        else {
            return
        }

        if let error = error {
            session.activeWrite = nil
            active.result.error(
                .writeError,
                message: "BLE write failed: \(error.localizedDescription)"
            )
            pumpNextWriteIfIdle(for: peripheral.identifier)
            return
        }

        if active.chunker.isComplete {
            session.activeWrite = nil
            active.result.success(true)
            pumpNextWriteIfIdle(for: peripheral.identifier)
            return
        }

        let sendNext = { [weak self] in
            guard let self = self,
                  let currentSession = self.sessions[peripheral.identifier],
                  let currentActive = currentSession.activeWrite,
                  let nextSlice = currentActive.chunker.nextChunk()
            else {
                return
            }
            peripheral.writeValue(nextSlice, for: characteristic, type: .withResponse)
        }

        if active.chunkDelayMs > 0 {
            cbQueue.asyncAfter(
                deadline: .now() + .milliseconds(active.chunkDelayMs),
                execute: sendNext
            )
        } else {
            sendNext()
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        drainWithoutResponseChunks(for: peripheral.identifier)
    }

    // MARK: - Internal Helpers (Must be called on `cbQueue`)

    private func ensureCentralManager() -> CBCentralManager {
        if let existing = centralManager {
            return existing
        }
        let created = CBCentralManager(delegate: self, queue: cbQueue)
        centralManager = created
        return created
    }

    private func whenCentralStateKnown(_ callback: @escaping (CBManagerState) -> Void) {
        let manager = ensureCentralManager()
        if manager.state != .unknown {
            callback(manager.state)
            return
        }
        stateWaiters.append(callback)
    }

    private func currentAuthorization() -> CBManagerAuthorization {
        if #available(iOS 13.1, *) {
            return CBManager.authorization
        } else {
            return ensureCentralManager().authorization
        }
    }

    private func completeConnectWithDiscoveryFailure(
        uuid: UUID,
        session: PeripheralSession,
        message: String
    ) {
        session.connectTimeoutItem?.cancel()
        session.connectTimeoutItem = nil
        let callbacks = session.connectCallbacks
        session.connectCallbacks.removeAll()
        sessions.removeValue(forKey: uuid)
        centralManager?.cancelPeripheralConnection(session.peripheral)
        emitConnectionEvent(
            deviceMap: session.peripheral.toDeviceMap(),
            state: "disconnected",
            error: message
        )
        callbacks.forEach {
            $0.error(.discoveryError, message: message)
        }
    }

    private func pumpNextWriteIfIdle(for uuid: UUID) {
        guard let session = sessions[uuid],
              session.activeWrite == nil,
              !session.writeQueue.isEmpty
        else {
            return
        }

        let op = session.writeQueue.removeFirst()
        guard session.peripheral.state == .connected,
              let characteristic = session.writableCharacteristic
        else {
            op.result.error(.notConnected, message: "Device is no longer connected.")
            pumpNextWriteIfIdle(for: uuid)
            return
        }

        let props = characteristic.properties
        let writeType: CBCharacteristicWriteType
        if props.contains(.write) {
            writeType = .withResponse
        } else if props.contains(.writeWithoutResponse) {
            writeType = .withoutResponse
        } else {
            op.result.error(
                .writeError,
                message: "Characteristic does not support writing bytes."
            )
            pumpNextWriteIfIdle(for: uuid)
            return
        }

        let negotiatedLimit = max(1, session.peripheral.maximumWriteValueLength(for: writeType))
        let effectiveChunkSize: Int
        if let userChunk = op.requestedChunkSize, userChunk > 0 {
            effectiveChunkSize = min(negotiatedLimit, userChunk)
        } else {
            effectiveChunkSize = negotiatedLimit
        }

        let chunker = DataChunker(data: op.data, maxChunkSize: effectiveChunkSize)
        let active = ActiveWrite(
            chunker: chunker,
            characteristic: characteristic,
            writeType: writeType,
            chunkDelayMs: op.chunkDelayMs,
            result: op.result
        )
        session.activeWrite = active

        switch writeType {
        case .withResponse:
            if let firstChunk = chunker.nextChunk() {
                session.peripheral.writeValue(
                    firstChunk,
                    for: characteristic,
                    type: .withResponse
                )
            } else {
                session.activeWrite = nil
                op.result.success(true)
                pumpNextWriteIfIdle(for: uuid)
            }

        case .withoutResponse:
            drainWithoutResponseChunks(for: uuid)

        @unknown default:
            session.activeWrite = nil
            op.result.error(.writeError, message: "Unsupported BLE write type.")
            pumpNextWriteIfIdle(for: uuid)
        }
    }

    private func drainWithoutResponseChunks(for uuid: UUID) {
        guard let session = sessions[uuid],
              let active = session.activeWrite,
              active.writeType == .withoutResponse
        else {
            return
        }

        while !active.chunker.isComplete {
            guard session.peripheral.canSendWriteWithoutResponse else {
                // CoreBluetooth transmit queue is full; `peripheralIsReady(toSendWriteWithoutResponse:)`
                // will resume draining automatically.
                return
            }
            guard let chunk = active.chunker.nextChunk() else {
                break
            }
            session.peripheral.writeValue(
                chunk,
                for: active.characteristic,
                type: .withoutResponse
            )
            if !active.chunker.isComplete && active.chunkDelayMs > 0 {
                cbQueue.asyncAfter(deadline: .now() + .milliseconds(active.chunkDelayMs)) { [weak self] in
                    self?.drainWithoutResponseChunks(for: uuid)
                }
                return
            }
        }

        session.activeWrite = nil
        active.result.success(true)
        pumpNextWriteIfIdle(for: uuid)
    }

    private func failPendingOperations(
        in session: PeripheralSession,
        code: FluetoothErrorCode,
        message: String
    ) {
        let connectCbs = session.connectCallbacks
        session.connectCallbacks.removeAll()
        connectCbs.forEach { $0.error(code, message: message) }

        if let active = session.activeWrite {
            session.activeWrite = nil
            active.result.error(code, message: message)
        }

        let queuedWrites = session.writeQueue
        session.writeQueue.removeAll()
        queuedWrites.forEach { $0.result.error(code, message: message) }
    }

    private func mapAdapterState(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn:
            return "on"
        case .poweredOff:
            return "off"
        case .resetting:
            return "turningOff"
        case .unauthorized:
            return "unauthorized"
        case .unsupported:
            return "unavailable"
        case .unknown:
            return "unknown"
        @unknown default:
            return "unknown"
        }
    }

    private func emitConnectionEvent(
        deviceMap: [String: String],
        state: String,
        error: String?
    ) {
        let payload: [String: Any?] = [
            "type": "connectionState",
            "device": deviceMap,
            "state": state,
            "error": error
        ]
        DispatchQueue.main.async { [onEvent] in
            onEvent(payload)
        }
    }

    private func emitAdapterEvent(state: String) {
        let payload: [String: Any?] = [
            "type": "adapterState",
            "state": state
        ]
        DispatchQueue.main.async { [onEvent] in
            onEvent(payload)
        }
    }
}

private extension CBPeripheral {
    func toDeviceMap() -> [String: String] {
        [
            "id": identifier.uuidString,
            "name": name ?? ""
        ]
    }
}
