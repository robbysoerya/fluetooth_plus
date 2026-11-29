import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'fluetooth_device.dart';
import 'fluetooth_event.dart';
import 'method_channel_fluetooth.dart';

/// Platform interface that platform-specific implementations of `fluetooth_plus` extend.
abstract class FluetoothPlatform extends PlatformInterface {
  FluetoothPlatform() : super(token: _token);

  static final Object _token = Object();

  static FluetoothPlatform _instance = MethodChannelFluetooth();

  /// The default instance of [FluetoothPlatform] to use.
  static FluetoothPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [FluetoothPlatform].
  static set instance(FluetoothPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Whether Bluetooth is currently powered on and authorized on the device.
  Future<bool> get isAvailable {
    throw UnimplementedError('isAvailable has not been implemented.');
  }

  /// Checks whether required Bluetooth runtime permissions are granted.
  Future<bool> hasPermissions() {
    throw UnimplementedError('hasPermissions() has not been implemented.');
  }

  /// Requests required Bluetooth runtime permissions from the user if needed.
  Future<bool> requestPermissions() {
    throw UnimplementedError('requestPermissions() has not been implemented.');
  }

  /// Discovers available Bluetooth devices.
  ///
  /// - **Android**: Returns paired (bonded) Bluetooth devices.
  /// - **iOS**: Scans for nearby CoreBluetooth (BLE) peripherals for [scanDuration].
  Future<List<FluetoothDevice>> getAvailableDevices({
    Duration scanDuration = const Duration(seconds: 3),
  }) {
    throw UnimplementedError('getAvailableDevices() has not been implemented.');
  }

  /// Connects to the device identified by [deviceId].
  ///
  /// On iOS, resolves only after writable GATT characteristics have been discovered.
  Future<FluetoothDevice> connect(
    String deviceId, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    throw UnimplementedError('connect() has not been implemented.');
  }

  /// Checks whether [deviceId] currently has an active connection.
  Future<bool> isConnected(String deviceId) {
    throw UnimplementedError('isConnected() has not been implemented.');
  }

  /// Returns all currently connected Bluetooth devices.
  Future<List<FluetoothDevice>> getConnectedDevices() {
    throw UnimplementedError('getConnectedDevices() has not been implemented.');
  }

  /// Sends raw [bytes] to the connected device [deviceId].
  ///
  /// Optional [chunkSize] and [chunkDelay] can throttle writes for printers
  /// with small receive buffers.
  Future<void> sendBytes(
    List<int> bytes,
    String deviceId, {
    int? chunkSize,
    Duration chunkDelay = Duration.zero,
  }) {
    throw UnimplementedError('sendBytes() has not been implemented.');
  }

  /// Disconnects a specific [deviceId]. No-op if the device is not connected.
  Future<void> disconnectDevice(String deviceId) {
    throw UnimplementedError('disconnectDevice() has not been implemented.');
  }

  /// Disconnects all currently connected devices.
  Future<void> disconnect() {
    throw UnimplementedError('disconnect() has not been implemented.');
  }

  /// Broadcast stream of adapter and peripheral connection state changes.
  Stream<FluetoothEvent> get events {
    throw UnimplementedError('events has not been implemented.');
  }
}
