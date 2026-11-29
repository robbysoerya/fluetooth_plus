import 'package:flutter/services.dart';

/// Standardized error codes surfaced by `fluetooth_plus`.
enum FluetoothErrorCode {
  permissionDenied,
  bluetoothUnavailable,
  deviceNotFound,
  notConnected,
  connectionFailed,
  discoveryFailed,
  writeFailed,
  invalidArgument,
  timeout,
  unknown;

  static FluetoothErrorCode fromNativeCode(String code) {
    switch (code) {
      case 'FLUETOOTH_PERMISSION_DENIED':
        return FluetoothErrorCode.permissionDenied;
      case 'FLUETOOTH_UNAVAILABLE':
        return FluetoothErrorCode.bluetoothUnavailable;
      case 'FLUETOOTH_DEVICE_NOT_FOUND':
        return FluetoothErrorCode.deviceNotFound;
      case 'FLUETOOTH_NOT_CONNECTED':
        return FluetoothErrorCode.notConnected;
      case 'FLUETOOTH_CONNECT_ERROR':
        return FluetoothErrorCode.connectionFailed;
      case 'FLUETOOTH_DISCOVERY_ERROR':
        return FluetoothErrorCode.discoveryFailed;
      case 'FLUETOOTH_WRITE_ERROR':
        return FluetoothErrorCode.writeFailed;
      case 'FLUETOOTH_INVALID_ARGUMENT':
        return FluetoothErrorCode.invalidArgument;
      case 'FLUETOOTH_TIMEOUT':
        return FluetoothErrorCode.timeout;
      default:
        return FluetoothErrorCode.unknown;
    }
  }
}

/// Typed exception thrown when a Bluetooth operation fails.
class FluetoothException implements Exception {
  const FluetoothException({
    required this.code,
    required this.message,
    this.nativeCode,
    this.details,
  });

  factory FluetoothException.fromPlatformException(PlatformException error) {
    return FluetoothException(
      code: FluetoothErrorCode.fromNativeCode(error.code),
      message: error.message ?? 'Unknown Bluetooth error (${error.code})',
      nativeCode: error.code,
      details: error.details,
    );
  }

  final FluetoothErrorCode code;
  final String message;
  final String? nativeCode;
  final Object? details;

  @override
  String toString() => 'FluetoothException(${code.name}): $message';
}
