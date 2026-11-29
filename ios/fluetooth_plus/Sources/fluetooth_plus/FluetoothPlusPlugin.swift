import Flutter
import Foundation

public final class FluetoothPlusPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private static let methodChannelName = "dev.robbysoerya.fluetooth_plus/methods"
    private static let eventChannelName = "dev.robbysoerya.fluetooth_plus/events"

    private var eventSink: FlutterEventSink?
    private lazy var manager = FluetoothManager { [weak self] payload in
        self?.eventSink?(payload)
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let methodChannel = FlutterMethodChannel(
            name: methodChannelName,
            binaryMessenger: registrar.messenger()
        )
        let eventChannel = FlutterEventChannel(
            name: eventChannelName,
            binaryMessenger: registrar.messenger()
        )

        let instance = FluetoothPlusPlugin()
        registrar.publish(instance)
        registrar.addMethodCallDelegate(instance, channel: methodChannel)
        eventChannel.setStreamHandler(instance)
    }

    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        eventSink = nil
        manager.dispose()
    }

    public func onListen(
        withArguments arguments: Any?,
        eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }

    public func handle(_ call: FlutterMethodCall, result rawResult: @escaping FlutterResult) {
        let result = MainThreadFlutterResult(rawResult)

        switch call.method {
        case "isAvailable":
            manager.checkIsAvailable(result: result)

        case "hasPermissions":
            manager.hasPermissions(result: result)

        case "requestPermissions":
            manager.requestPermissions(result: result)

        case "getAvailableDevices":
            let scanDurationMs = Self.extractIntArg(call.arguments, key: "scanDurationMs") ?? 3000
            manager.getAvailableDevices(scanDurationMs: scanDurationMs, result: result)

        case "connect":
            guard let deviceId = Self.extractStringArg(call.arguments, key: "deviceId"),
                  !deviceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                result.error(
                    .invalidArgument,
                    message: "Method [connect] requires a non-empty 'deviceId' string."
                )
                return
            }
            let timeoutMs = Self.extractIntArg(call.arguments, key: "timeoutMs") ?? 10_000
            manager.connect(uuidString: deviceId, timeoutMs: timeoutMs, result: result)

        case "isConnected":
            guard let deviceId = Self.extractStringArg(call.arguments, key: "deviceId"),
                  !deviceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                result.error(
                    .invalidArgument,
                    message: "Method [isConnected] requires a non-empty 'deviceId' string."
                )
                return
            }
            manager.isConnected(uuidString: deviceId, result: result)

        case "getConnectedDevices":
            manager.getConnectedDevices(result: result)

        case "sendBytes":
            guard let args = call.arguments as? [String: Any] else {
                result.error(
                    .invalidArgument,
                    message: "Method [sendBytes] expects a dictionary argument."
                )
                return
            }
            let deviceId = (args["deviceId"] as? String) ?? (args["device"] as? String)
            guard let targetId = deviceId,
                  !targetId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let typedBytes = args["bytes"] as? FlutterStandardTypedData
            else {
                result.error(
                    .invalidArgument,
                    message: "Method [sendBytes] requires 'bytes' (Uint8List) and non-empty 'deviceId'."
                )
                return
            }
            let chunkSize = (args["chunkSize"] as? NSNumber)?.intValue
            let chunkDelayMs = (args["chunkDelayMs"] as? NSNumber)?.intValue ?? 0
            manager.sendBytes(
                typedBytes.data,
                uuidString: targetId,
                chunkSize: chunkSize,
                chunkDelayMs: chunkDelayMs,
                result: result
            )

        case "disconnectDevice":
            guard let deviceId = Self.extractStringArg(call.arguments, key: "deviceId"),
                  !deviceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                result.error(
                    .invalidArgument,
                    message: "Method [disconnectDevice] requires a non-empty 'deviceId' string."
                )
                return
            }
            manager.disconnectDevice(uuidString: deviceId, result: result)

        case "disconnect":
            manager.disconnectAll(result: result)

        default:
            result.notImplemented()
        }
    }

    private static func extractStringArg(_ raw: Any?, key: String) -> String? {
        if let str = raw as? String {
            return str
        }
        if let dict = raw as? [String: Any] {
            return dict[key] as? String
        }
        return nil
    }

    private static func extractIntArg(_ raw: Any?, key: String) -> Int? {
        guard let dict = raw as? [String: Any],
              let number = dict[key] as? NSNumber
        else {
            return nil
        }
        return number.intValue
    }
}
