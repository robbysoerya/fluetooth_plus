# fluetooth_plus

A Flutter plugin for discovering, connecting to, and sending raw bytes to Bluetooth devices (such as ESC/POS thermal receipt printers) on **Android** and **iOS**.

## Platform Transport Overview

> **Important:** Android and iOS use different underlying Bluetooth transports due to Apple's MFi restrictions on Classic Serial Port Profile (SPP).

| Platform | Transport | Device Discovery | Device ID Format |
|---|---|---|---|
| **Android** | **Bluetooth Classic (RFCOMM / SPP)** (`00001101-0000-1000-8000-00805F9B34FB`) | Reads system-paired (`bonded`) devices | MAC Address (`AA:BB:CC:DD:EE:FF`) |
| **iOS** | **CoreBluetooth (BLE GATT)** | Scans nearby BLE peripherals & discovers writable GATT characteristics | UUID (`XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX`) |

If your app targets **both** Android and iOS with the same printer model, choose a **dual-mode (Classic + BLE)** thermal printer.

---

## Setup

### Android
- **Minimum SDK**: `minSdk = 21` (Android 5.0+).
- The plugin automatically declares and merges the required manifest permissions:
  - `BLUETOOTH` & `BLUETOOTH_ADMIN` (`maxSdkVersion="30"`)
  - `BLUETOOTH_CONNECT` (Android 12 / API 31+)
- Runtime `BLUETOOTH_CONNECT` permission prompts are handled natively by `fluetooth_plus`—no external permission plugin is required.

### iOS
- **Minimum Deployment Target**: iOS `13.0+` (supports both **CocoaPods** and **Swift Package Manager**).
- Add `NSBluetoothAlwaysUsageDescription` to `ios/Runner/Info.plist`:

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>Bluetooth is used to connect and send print data to your thermal printer.</string>
```

---

## Usage

```dart
import 'package:fluetooth_plus/fluetooth_plus.dart';

final fluetooth = Fluetooth.instance;

// 1. Check availability & permissions
final bool available = await fluetooth.isAvailable;

// 2. Discover devices (paired devices on Android; 3s BLE scan on iOS)
final List<FluetoothDevice> devices = await fluetooth.getAvailableDevices(
  scanDuration: const Duration(seconds: 3),
);

// 3. Connect to a printer (supports multiple simultaneous printers)
final FluetoothDevice printer = await fluetooth.connect(
  devices.first.id,
  timeout: const Duration(seconds: 10),
);

// 4. Send raw bytes (e.g. ESC/POS commands)
await fluetooth.sendBytes(
  <int>[0x1B, 0x40, ...], // ESC @ + receipt payload
  printer.id,
  // Optional: throttle writes for printers with small receive buffers
  chunkSize: 256,
  chunkDelay: const Duration(milliseconds: 10),
);

// 5. Disconnect a single printer or all printers
await fluetooth.disconnectDevice(printer.id);
await fluetooth.disconnect();
```

### Reactive Connection & Adapter Streams

Listen for unexpected printer disconnects (power-off / out-of-range) and host Bluetooth adapter changes:

```dart
fluetooth.connectionEvents.listen((FluetoothConnectionEvent event) {
  print('${event.device.name}: ${event.state.name} (${event.errorMessage ?? "ok"})');
});

fluetooth.adapterStateStream.listen((FluetoothAdapterState state) {
  print('Bluetooth adapter: ${state.name}');
});
```

### Error Handling

All native failures throw a typed `FluetoothException` with a `FluetoothErrorCode`:

```dart
try {
  await fluetooth.connect(deviceId);
} on FluetoothException catch (e) {
  switch (e.code) {
    case FluetoothErrorCode.permissionDenied:
      // Guide user to app settings
      break;
    case FluetoothErrorCode.timeout:
    case FluetoothErrorCode.connectionFailed:
      // Prompt user to check printer power
      break;
    default:
      print('Bluetooth error: ${e.message}');
  }
}
```

### Unit Testing in Your App

`fluetooth_plus` uses `plugin_platform_interface`. Override `FluetoothPlatform.instance` in tests:

```dart
class FakeFluetoothPlatform extends FluetoothPlatform
    with MockPlatformInterfaceMixin {
  @override
  Future<bool> get isAvailable async => true;
}

setUp(() {
  FluetoothPlatform.instance = FakeFluetoothPlatform();
});
```

---

## Migrating from `1.x` to `2.0.0`

1. **Import path**: Change `import 'package:fluetooth_plus/fluetooth.dart';` to `import 'package:fluetooth_plus/fluetooth_plus.dart';` (`fluetooth.dart` remains as a deprecated re-export).
2. **Pluralized getter**: Replace `getConnectedDevice()` with `getConnectedDevices()` (`getConnectedDevice()` remains as a deprecated alias).
3. **Typed exceptions**: Catch `FluetoothException` instead of raw `PlatformException`.
4. **Removed transitive `permission_handler` dependency**: If your app imported `permission_handler` transitively through `fluetooth_plus`, declare it directly in your app's `pubspec.yaml`.
