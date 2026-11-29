## 2.0.0

- **Breaking / Packaging**:
  - Added canonical `package:fluetooth_plus/fluetooth_plus.dart` library entrypoint (`fluetooth.dart` retained as `@Deprecated` re-export).
  - Removed external `permission_handler` dependency; Android 12+ (`BLUETOOTH_CONNECT`) runtime permission checks and prompts are now handled natively.
  - Updated minimum constraints to Dart `^3.5.0`, Flutter `>=3.24.0`, Android `compileSdk 36` / `AGP 8.11` / Java 17 (`minSdk 21`), and iOS `13.0+`.
  - Renamed native plugin namespace/classes (`dev.robbysoerya.fluetooth_plus.FluetoothPlusPlugin`) to prevent symbol collisions with upstream `fluetooth`.
- **Features**:
  - Adopted `plugin_platform_interface` (`FluetoothPlatform` & `MethodChannelFluetooth`) for first-class testability and Wasm-safe platform checks.
  - Added reactive `events`, `connectionEvents`, and `adapterStateStream` via `EventChannel` (including Android `ACTION_ACL_DISCONNECTED` and adapter state broadcasts).
  - Added typed `FluetoothException` and `FluetoothErrorCode` mapping.
  - Added configurable `scanDuration` in `getAvailableDevices()`, connection `timeout` in `connect()`, and optional `chunkSize` / `chunkDelay` write pacing in `sendBytes()`.
  - Added `hasPermissions()`, `requestPermissions()`, and `getConnectedDevices()` (with `@Deprecated` `getConnectedDevice()` alias).
  - Added Swift Package Manager (`Package.swift`) and Apple Privacy Manifest (`PrivacyInfo.xcprivacy`) support alongside CocoaPods on iOS.
- **Bug Fixes**:
  - **iOS**: Fixed broken `connect()` return payload, double-invoked `isConnected()` callback, `DeferredExecutor` deadlocks, concurrent CoreBluetooth queue races, service discovery races, multi-device state wipes, and unchunked `.withoutResponse` writes.
  - **Android**: Fixed off-UI-thread `MethodChannel.Result` completions, `Throwable` codec crash in `result.error`, UI-thread blocking `disconnect()` calls, RFCOMM socket descriptor leaks, nullable `BluetoothDevice.name` / `BluetoothAdapter` NPEs, and missing `connect()` permission checks.

## 1.0.1

- Updated library name and package metadata for pub.dev publication.

## 1.0.0

- Forked from [fluetooth](https://github.com/youtaplibrary/fluetooth)
- Fixed deprecated code in test files
- Improved stability and performance

## 0.0.6

- fix(android): remove unused code that causes failure on ci/cd pipeline

## 0.0.5

- [fix(android): add conditions before disconnect device inside `FluetoothManager.connect`](https://github.com/iandis/fluetooth/pull/13)

## 0.0.4

- [fix(android): add runtime permission for BLUETOOTH_CONNECT for Android 12](https://github.com/iandis/fluetooth/pull/11)

## 0.0.3

- [refactor(ios): implement byte chunking on iOS CoreBluetooth API](https://github.com/iandis/fluetooth/pull/9)

## 0.0.2

- fix typo on readme
- fix android method (unresolved reference)
- change error message on `sendBytes` **(iOS)**

## 0.0.1

- add support for both `Android` and `iOS`
- add examples
