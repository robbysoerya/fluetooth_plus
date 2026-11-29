import Flutter
import Foundation

enum FluetoothErrorCode: String {
    case permissionDenied = "FLUETOOTH_PERMISSION_DENIED"
    case unavailable = "FLUETOOTH_UNAVAILABLE"
    case deviceNotFound = "FLUETOOTH_DEVICE_NOT_FOUND"
    case notConnected = "FLUETOOTH_NOT_CONNECTED"
    case connectError = "FLUETOOTH_CONNECT_ERROR"
    case discoveryError = "FLUETOOTH_DISCOVERY_ERROR"
    case writeError = "FLUETOOTH_WRITE_ERROR"
    case invalidArgument = "FLUETOOTH_INVALID_ARGUMENT"
    case timeout = "FLUETOOTH_TIMEOUT"
    case unknown = "FLUETOOTH_ERROR"
}

enum FluetoothErrorFactory {
    static func make(
        _ code: FluetoothErrorCode,
        message: String,
        details: String? = nil
    ) -> FlutterError {
        FlutterError(code: code.rawValue, message: message, details: details)
    }
}

/// Thread-safe, idempotent wrapper ensuring `FlutterResult` is invoked at most once
/// and always on `DispatchQueue.main`.
final class MainThreadFlutterResult {
    private let lock = NSLock()
    private var completed = false
    private let delegate: FlutterResult

    init(_ delegate: @escaping FlutterResult) {
        self.delegate = delegate
    }

    func success(_ value: Any?) {
        complete(with: value)
    }

    func error(
        _ code: FluetoothErrorCode,
        message: String,
        details: String? = nil
    ) {
        complete(with: FluetoothErrorFactory.make(code, message: message, details: details))
    }

    func notImplemented() {
        complete(with: FlutterMethodNotImplemented)
    }

    private func complete(with payload: Any?) {
        lock.lock()
        if completed {
            lock.unlock()
            return
        }
        completed = true
        lock.unlock()

        if Thread.isMainThread {
            delegate(payload)
        } else {
            DispatchQueue.main.async { [delegate] in
                delegate(payload)
            }
        }
    }
}
