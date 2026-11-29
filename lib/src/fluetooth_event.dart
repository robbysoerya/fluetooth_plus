import 'fluetooth_device.dart';

/// State of a Bluetooth peripheral/socket connection.
enum FluetoothConnectionState {
  connecting,
  connected,
  disconnected;

  static FluetoothConnectionState fromString(String value) {
    switch (value) {
      case 'connecting':
        return FluetoothConnectionState.connecting;
      case 'connected':
        return FluetoothConnectionState.connected;
      case 'disconnected':
      default:
        return FluetoothConnectionState.disconnected;
    }
  }
}

/// State of the host device's Bluetooth adapter.
enum FluetoothAdapterState {
  unknown,
  unavailable,
  unauthorized,
  off,
  turningOn,
  on,
  turningOff;

  static FluetoothAdapterState fromString(String value) {
    switch (value) {
      case 'unavailable':
        return FluetoothAdapterState.unavailable;
      case 'unauthorized':
        return FluetoothAdapterState.unauthorized;
      case 'off':
        return FluetoothAdapterState.off;
      case 'turningOn':
        return FluetoothAdapterState.turningOn;
      case 'on':
        return FluetoothAdapterState.on;
      case 'turningOff':
        return FluetoothAdapterState.turningOff;
      case 'unknown':
      default:
        return FluetoothAdapterState.unknown;
    }
  }
}

/// Reactive event emitted by [Fluetooth.events].
sealed class FluetoothEvent {
  const FluetoothEvent();

  factory FluetoothEvent.fromMap(Map<Object?, Object?> map) {
    final Object? type = map['type'];
    switch (type) {
      case 'connectionState':
        final Map<Object?, Object?>? rawDevice =
            map['device'] as Map<Object?, Object?>?;
        final FluetoothDevice device = rawDevice != null
            ? FluetoothDevice.fromMap(rawDevice)
            : FluetoothDevice(
                id: (map['deviceId'] as String?) ?? 'unknown',
                name: (map['deviceName'] as String?) ?? '',
              );
        return FluetoothConnectionEvent(
          device: device,
          state: FluetoothConnectionState.fromString(
            (map['state'] as String?) ?? 'disconnected',
          ),
          errorMessage: map['error'] as String?,
        );
      case 'adapterState':
        return FluetoothAdapterStateEvent(
          state: FluetoothAdapterState.fromString(
            (map['state'] as String?) ?? 'unknown',
          ),
        );
      default:
        throw FormatException('Unknown FluetoothEvent payload: $map');
    }
  }
}

/// Emitted whenever a Bluetooth device connects, starts connecting, or disconnects.
final class FluetoothConnectionEvent extends FluetoothEvent {
  const FluetoothConnectionEvent({
    required this.device,
    required this.state,
    this.errorMessage,
  });

  final FluetoothDevice device;
  final FluetoothConnectionState state;
  final String? errorMessage;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FluetoothConnectionEvent &&
        other.device == device &&
        other.state == state &&
        other.errorMessage == errorMessage;
  }

  @override
  int get hashCode => Object.hash(device, state, errorMessage);

  @override
  String toString() =>
      'FluetoothConnectionEvent(device: $device, state: ${state.name}, errorMessage: $errorMessage)';
}

/// Emitted whenever the host Bluetooth adapter changes power or authorization state.
final class FluetoothAdapterStateEvent extends FluetoothEvent {
  const FluetoothAdapterStateEvent({
    required this.state,
  });

  final FluetoothAdapterState state;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FluetoothAdapterStateEvent && other.state == state;
  }

  @override
  int get hashCode => state.hashCode;

  @override
  String toString() => 'FluetoothAdapterStateEvent(state: ${state.name})';
}
