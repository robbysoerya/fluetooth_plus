import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'fluetooth_device.dart';
import 'fluetooth_event.dart';
import 'fluetooth_exception.dart';
import 'fluetooth_platform_interface.dart';

/// [FluetoothPlatform] implementation backed by Flutter [MethodChannel] and [EventChannel].
class MethodChannelFluetooth extends FluetoothPlatform {
  MethodChannelFluetooth({
    @visibleForTesting MethodChannel? methodChannel,
    @visibleForTesting EventChannel? eventChannel,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(methodChannelName),
        _eventChannel = eventChannel ?? const EventChannel(eventChannelName);

  static const String methodChannelName =
      'dev.robbysoerya.fluetooth_plus/methods';
  static const String eventChannelName =
      'dev.robbysoerya.fluetooth_plus/events';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Stream<FluetoothEvent>? _eventsStream;

  void _ensureSupportedPlatform() {
    if (kIsWeb) {
      throw UnsupportedError('fluetooth_plus is not supported on Web.');
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        return;
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        throw UnsupportedError(
          'fluetooth_plus is only supported on Android and iOS '
          '(current platform: ${defaultTargetPlatform.name}).',
        );
    }
  }

  static void _validateDeviceId(String deviceId) {
    if (deviceId.trim().isEmpty) {
      throw ArgumentError.value(
        deviceId,
        'deviceId',
        'Device identifier cannot be empty.',
      );
    }
  }

  Future<T> _guardPlatformCall<T>(Future<T> Function() action) async {
    _ensureSupportedPlatform();
    try {
      return await action();
    } on PlatformException catch (error) {
      throw FluetoothException.fromPlatformException(error);
    }
  }

  @override
  Future<bool> get isAvailable {
    return _guardPlatformCall<bool>(() async {
      return await _methodChannel.invokeMethod<bool>('isAvailable') ?? false;
    });
  }

  @override
  Future<bool> hasPermissions() {
    return _guardPlatformCall<bool>(() async {
      return await _methodChannel.invokeMethod<bool>('hasPermissions') ?? false;
    });
  }

  @override
  Future<bool> requestPermissions() {
    return _guardPlatformCall<bool>(() async {
      return await _methodChannel.invokeMethod<bool>('requestPermissions') ??
          false;
    });
  }

  @override
  Future<List<FluetoothDevice>> getAvailableDevices({
    Duration scanDuration = const Duration(seconds: 3),
  }) {
    if (scanDuration.isNegative) {
      throw ArgumentError.value(
        scanDuration,
        'scanDuration',
        'Scan duration cannot be negative.',
      );
    }
    return _guardPlatformCall<List<FluetoothDevice>>(() async {
      final List<Map<Object?, Object?>>? rawDevices =
          await _methodChannel.invokeListMethod<Map<Object?, Object?>>(
        'getAvailableDevices',
        <String, Object>{
          'scanDurationMs': scanDuration.inMilliseconds,
        },
      );
      if (rawDevices == null || rawDevices.isEmpty) {
        return const <FluetoothDevice>[];
      }
      return List<FluetoothDevice>.unmodifiable(
        rawDevices.map<FluetoothDevice>(FluetoothDevice.fromMap),
      );
    });
  }

  @override
  Future<FluetoothDevice> connect(
    String deviceId, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    _validateDeviceId(deviceId);
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'Connection timeout must be positive.',
      );
    }
    return _guardPlatformCall<FluetoothDevice>(() async {
      final Map<Object?, Object?>? rawDevice =
          await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'connect',
        <String, Object>{
          'deviceId': deviceId,
          'timeoutMs': timeout.inMilliseconds,
        },
      );
      if (rawDevice == null) {
        throw const FluetoothException(
          code: FluetoothErrorCode.connectionFailed,
          message: 'Native connect call returned null device payload.',
        );
      }
      return FluetoothDevice.fromMap(rawDevice);
    });
  }

  @override
  Future<bool> isConnected(String deviceId) {
    _validateDeviceId(deviceId);
    return _guardPlatformCall<bool>(() async {
      return await _methodChannel.invokeMethod<bool>(
            'isConnected',
            <String, Object>{'deviceId': deviceId},
          ) ??
          false;
    });
  }

  @override
  Future<List<FluetoothDevice>> getConnectedDevices() {
    return _guardPlatformCall<List<FluetoothDevice>>(() async {
      final List<Map<Object?, Object?>>? rawDevices = await _methodChannel
          .invokeListMethod<Map<Object?, Object?>>('getConnectedDevices');
      if (rawDevices == null || rawDevices.isEmpty) {
        return const <FluetoothDevice>[];
      }
      return List<FluetoothDevice>.unmodifiable(
        rawDevices.map<FluetoothDevice>(FluetoothDevice.fromMap),
      );
    });
  }

  @override
  Future<void> sendBytes(
    List<int> bytes,
    String deviceId, {
    int? chunkSize,
    Duration chunkDelay = Duration.zero,
  }) {
    _validateDeviceId(deviceId);
    if (chunkSize != null && chunkSize <= 0) {
      throw ArgumentError.value(
        chunkSize,
        'chunkSize',
        'Chunk size must be greater than zero.',
      );
    }
    if (chunkDelay.isNegative) {
      throw ArgumentError.value(
        chunkDelay,
        'chunkDelay',
        'Chunk delay cannot be negative.',
      );
    }
    if (bytes.isEmpty) {
      return Future<void>.value();
    }
    return _guardPlatformCall<void>(() async {
      final Uint8List payload =
          bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
      await _methodChannel.invokeMethod<bool>(
        'sendBytes',
        <String, Object?>{
          'bytes': payload,
          'deviceId': deviceId,
          'chunkSize': chunkSize,
          'chunkDelayMs': chunkDelay.inMilliseconds,
        },
      );
    });
  }

  @override
  Future<void> disconnectDevice(String deviceId) {
    _validateDeviceId(deviceId);
    return _guardPlatformCall<void>(() async {
      await _methodChannel.invokeMethod<bool>(
        'disconnectDevice',
        <String, Object>{'deviceId': deviceId},
      );
    });
  }

  @override
  Future<void> disconnect() {
    return _guardPlatformCall<void>(() async {
      await _methodChannel.invokeMethod<bool>('disconnect');
    });
  }

  @override
  Stream<FluetoothEvent> get events {
    _ensureSupportedPlatform();
    return _eventsStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((Object? raw) => raw is Map<Object?, Object?>)
        .map<FluetoothEvent>(
          (Object? raw) =>
              FluetoothEvent.fromMap(raw! as Map<Object?, Object?>),
        );
  }
}
