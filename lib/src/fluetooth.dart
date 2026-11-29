import 'fluetooth_device.dart';
import 'fluetooth_event.dart';
import 'fluetooth_platform_interface.dart';

/// High-level facade for discovering, connecting, and sending raw bytes to
/// Bluetooth peripherals on Android and iOS.
///
/// ### Platform Transport Differences
/// - **Android**: Uses **Bluetooth Classic (RFCOMM / SPP)** (`00001101-0000-1000-8000-00805F9B34FB`)
///   with devices already paired in Android system settings.
/// - **iOS**: Uses **CoreBluetooth (BLE GATT)** by scanning nearby peripherals
///   and writing to a discovered writable characteristic.
class Fluetooth {
  factory Fluetooth() => instance;

  const Fluetooth._();

  /// Singleton entry point for `fluetooth_plus`.
  static const Fluetooth instance = Fluetooth._();

  FluetoothPlatform get _platform => FluetoothPlatform.instance;

  /// Whether Bluetooth is currently available, powered on, and authorized.
  Future<bool> get isAvailable => _platform.isAvailable;

  /// Checks whether required Bluetooth runtime permissions are granted.
  Future<bool> hasPermissions() => _platform.hasPermissions();

  /// Requests required Bluetooth runtime permissions from the user if needed.
  Future<bool> requestPermissions() => _platform.requestPermissions();

  /// Returns available Bluetooth devices.
  ///
  /// - **Android**: Returns paired (bonded) Bluetooth devices (`scanDuration` is ignored).
  /// - **iOS**: Scans for nearby BLE peripherals for [scanDuration] (defaults to 3 seconds).
  Future<List<FluetoothDevice>> getAvailableDevices({
    Duration scanDuration = const Duration(seconds: 3),
  }) {
    return _platform.getAvailableDevices(scanDuration: scanDuration);
  }

  /// Connects to [deviceId] within [timeout].
  ///
  /// On iOS, completes only after writable BLE characteristics are discovered
  /// and ready to accept bytes.
  Future<FluetoothDevice> connect(
    String deviceId, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    return _platform.connect(deviceId, timeout: timeout);
  }

  /// Returns `true` if [deviceId] is currently connected.
  Future<bool> isConnected(String deviceId) => _platform.isConnected(deviceId);

  /// Returns all currently connected Bluetooth devices.
  Future<List<FluetoothDevice>> getConnectedDevices() =>
      _platform.getConnectedDevices();

  /// Legacy alias for [getConnectedDevices].
  @Deprecated('Use getConnectedDevices() instead.')
  Future<List<FluetoothDevice>> getConnectedDevice() => getConnectedDevices();

  /// Sends raw [bytes] to the connected device [deviceId].
  ///
  /// Optionally specify [chunkSize] and [chunkDelay] to pace writes for
  /// thermal printers with small receive buffers.
  Future<void> sendBytes(
    List<int> bytes,
    String deviceId, {
    int? chunkSize,
    Duration chunkDelay = Duration.zero,
  }) {
    return _platform.sendBytes(
      bytes,
      deviceId,
      chunkSize: chunkSize,
      chunkDelay: chunkDelay,
    );
  }

  /// Disconnects a specific [deviceId].
  Future<void> disconnectDevice(String deviceId) =>
      _platform.disconnectDevice(deviceId);

  /// Disconnects all connected Bluetooth devices.
  Future<void> disconnect() => _platform.disconnect();

  /// Broadcast stream of all adapter and device connection events.
  Stream<FluetoothEvent> get events => _platform.events;

  /// Filtered broadcast stream of peripheral connection state changes.
  Stream<FluetoothConnectionEvent> get connectionEvents =>
      events.where((FluetoothEvent e) => e is FluetoothConnectionEvent).cast();

  /// Filtered broadcast stream of host Bluetooth adapter state changes.
  Stream<FluetoothAdapterState> get adapterStateStream => events
      .where((FluetoothEvent e) => e is FluetoothAdapterStateEvent)
      .map<FluetoothAdapterState>(
        (FluetoothEvent e) => (e as FluetoothAdapterStateEvent).state,
      );
}
