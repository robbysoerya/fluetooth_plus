import 'dart:async';

import 'package:fluetooth_plus/fluetooth_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _IllegalImplementsPlatform implements FluetoothPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFluetoothPlatform extends FluetoothPlatform
    with MockPlatformInterfaceMixin {
  bool available = true;

  @override
  Future<bool> get isAvailable async => available;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel methodChannel =
      MethodChannel(MethodChannelFluetooth.methodChannelName);
  const EventChannel eventChannel =
      EventChannel(MethodChannelFluetooth.eventChannelName);

  late List<MethodCall> recordedCalls;
  late FluetoothPlatform initialPlatform;

  setUp(() {
    recordedCalls = <MethodCall>[];
    initialPlatform = FluetoothPlatform.instance;
    FluetoothPlatform.instance = MethodChannelFluetooth();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(eventChannel, null);
    FluetoothPlatform.instance = initialPlatform;
    debugDefaultTargetPlatformOverride = null;
  });

  group('FluetoothDevice', () {
    test('serializes and compares value equality accurately', () {
      final FluetoothDevice a = FluetoothDevice.fromMap(const <String, Object?>{
        'id': 'AA:BB:CC:DD:EE:FF',
        'name': 'Receipt Printer',
      });
      const FluetoothDevice b = FluetoothDevice(
        id: 'AA:BB:CC:DD:EE:FF',
        name: 'Receipt Printer',
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.toMap(), <String, String>{
        'id': 'AA:BB:CC:DD:EE:FF',
        'name': 'Receipt Printer',
      });
      expect(a.toString(), contains('Receipt Printer'));
    });

    test('defaults missing or null name to empty string', () {
      final FluetoothDevice device = FluetoothDevice.fromMap(
        const <String, Object?>{'id': 'device-1', 'name': null},
      );
      expect(device.name, isEmpty);
    });

    test('throws FormatException when id is missing or empty', () {
      expect(
        () => FluetoothDevice.fromMap(const <String, Object?>{'name': 'X'}),
        throwsFormatException,
      );
      expect(
        () => FluetoothDevice.fromMap(
          const <String, Object?>{'id': '', 'name': 'X'},
        ),
        throwsFormatException,
      );
    });
  });

  group('FluetoothPlatform interface', () {
    test('default instance is MethodChannelFluetooth', () {
      expect(initialPlatform, isA<MethodChannelFluetooth>());
    });

    test('rejects classes that implement rather than extend FluetoothPlatform',
        () {
      expect(
        () {
          FluetoothPlatform.instance = _IllegalImplementsPlatform();
        },
        throwsAssertionError,
      );
    });

    test('allows overriding FluetoothPlatform.instance for unit tests',
        () async {
      final _FakeFluetoothPlatform fake = _FakeFluetoothPlatform()
        ..available = false;
      FluetoothPlatform.instance = fake;

      expect(await Fluetooth().isAvailable, isFalse);
    });
  });

  group('MethodChannelFluetooth operations', () {
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        recordedCalls.add(call);
        switch (call.method) {
          case 'isAvailable':
            return true;
          case 'hasPermissions':
            return true;
          case 'requestPermissions':
            return true;
          case 'getAvailableDevices':
            return <Map<String, String>>[
              <String, String>{'id': '00:11:22:33:44:55', 'name': 'POS-58'},
              <String, String>{'id': '66:77:88:99:AA:BB', 'name': ''},
            ];
          case 'connect':
            final Map<Object?, Object?> args =
                call.arguments as Map<Object?, Object?>;
            return <String, String>{
              'id': args['deviceId']! as String,
              'name': 'POS-58',
            };
          case 'isConnected':
            final Map<Object?, Object?> args =
                call.arguments as Map<Object?, Object?>;
            return args['deviceId'] == '00:11:22:33:44:55';
          case 'getConnectedDevices':
            return <Map<String, String>>[
              <String, String>{'id': '00:11:22:33:44:55', 'name': 'POS-58'},
            ];
          case 'sendBytes':
          case 'disconnectDevice':
          case 'disconnect':
            return true;
          default:
            return null;
        }
      });
    });

    test('checks availability and permissions', () async {
      expect(await Fluetooth().isAvailable, isTrue);
      expect(await Fluetooth().hasPermissions(), isTrue);
      expect(await Fluetooth().requestPermissions(), isTrue);
      expect(
        recordedCalls.map((MethodCall c) => c.method),
        <String>['isAvailable', 'hasPermissions', 'requestPermissions'],
      );
    });

    test('fetches available devices with custom scan duration', () async {
      final List<FluetoothDevice> devices = await Fluetooth()
          .getAvailableDevices(scanDuration: const Duration(seconds: 5));

      expect(devices, hasLength(2));
      expect(devices.first.name, 'POS-58');
      expect(devices.last.name, isEmpty);
      expect(recordedCalls.single.arguments, <String, Object>{
        'scanDurationMs': 5000,
      });
    });

    test('connects, checks connection state, and lists connected devices',
        () async {
      final FluetoothDevice connected = await Fluetooth().connect(
        '00:11:22:33:44:55',
        timeout: const Duration(seconds: 8),
      );
      expect(connected.id, '00:11:22:33:44:55');
      expect(recordedCalls.last.arguments, <String, Object>{
        'deviceId': '00:11:22:33:44:55',
        'timeoutMs': 8000,
      });

      expect(await Fluetooth().isConnected('00:11:22:33:44:55'), isTrue);
      expect(await Fluetooth().isConnected('FF:FF:FF:FF:FF:FF'), isFalse);

      final List<FluetoothDevice> connectedList =
          await Fluetooth().getConnectedDevices();
      expect(connectedList, <FluetoothDevice>[connected]);
    });

    test('sends Uint8List payload with optional chunking parameters', () async {
      await Fluetooth().sendBytes(
        <int>[0x1B, 0x40, 0x48, 0x69],
        '00:11:22:33:44:55',
        chunkSize: 128,
        chunkDelay: const Duration(milliseconds: 20),
      );

      final Map<Object?, Object?> sentArgs =
          recordedCalls.single.arguments as Map<Object?, Object?>;
      expect(sentArgs['bytes'], isA<Uint8List>());
      expect(
          sentArgs['bytes'], Uint8List.fromList(<int>[0x1B, 0x40, 0x48, 0x69]));
      expect(sentArgs['deviceId'], '00:11:22:33:44:55');
      expect(sentArgs['chunkSize'], 128);
      expect(sentArgs['chunkDelayMs'], 20);
    });

    test('skips platform channel invocation when sending empty byte list',
        () async {
      await Fluetooth().sendBytes(const <int>[], '00:11:22:33:44:55');
      expect(recordedCalls, isEmpty);
    });

    test('disconnects single device and all devices', () async {
      await Fluetooth().disconnectDevice('00:11:22:33:44:55');
      await Fluetooth().disconnect();

      expect(
        recordedCalls.map((MethodCall c) => c.method),
        <String>['disconnectDevice', 'disconnect'],
      );
    });
  });

  group('Validation and error handling', () {
    test('rejects invalid arguments before invoking native channel', () {
      expect(() => Fluetooth().connect('   '), throwsArgumentError);
      expect(
        () => Fluetooth().connect('id', timeout: Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => Fluetooth().getAvailableDevices(
          scanDuration: const Duration(seconds: -1),
        ),
        throwsArgumentError,
      );
      expect(
        () => Fluetooth().sendBytes(<int>[1], 'id', chunkSize: 0),
        throwsArgumentError,
      );
      expect(
        () => Fluetooth().sendBytes(
          <int>[1],
          'id',
          chunkDelay: const Duration(milliseconds: -5),
        ),
        throwsArgumentError,
      );
    });

    test('maps PlatformException codes to typed FluetoothException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
        throw PlatformException(
          code: 'FLUETOOTH_PERMISSION_DENIED',
          message: 'BLUETOOTH_CONNECT denied',
        );
      });

      await expectLater(
        () => Fluetooth().getAvailableDevices(),
        throwsA(
          isA<FluetoothException>()
              .having(
                (FluetoothException e) => e.code,
                'code',
                FluetoothErrorCode.permissionDenied,
              )
              .having(
                (FluetoothException e) => e.message,
                'message',
                'BLUETOOTH_CONNECT denied',
              ),
        ),
      );
    });

    test('throws UnsupportedError on unsupported desktop platforms', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await expectLater(
        () => Fluetooth().isAvailable,
        throwsUnsupportedError,
      );
    });
  });

  group('EventChannel streams', () {
    test('parses connection and adapter events into typed streams', () async {
      late MockStreamHandlerEventSink sink;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
        eventChannel,
        MockStreamHandler.inline(
          onListen: (Object? arguments, MockStreamHandlerEventSink events) {
            sink = events;
          },
        ),
      );

      final List<FluetoothConnectionEvent> connectionEvents =
          <FluetoothConnectionEvent>[];
      final List<FluetoothAdapterState> adapterStates =
          <FluetoothAdapterState>[];

      final StreamSubscription<FluetoothConnectionEvent> connSub =
          Fluetooth().connectionEvents.listen(connectionEvents.add);
      final StreamSubscription<FluetoothAdapterState> adapterSub =
          Fluetooth().adapterStateStream.listen(adapterStates.add);

      sink.success(<String, Object?>{
        'type': 'adapterState',
        'state': 'on',
      });
      sink.success(<String, Object?>{
        'type': 'connectionState',
        'device': <String, String>{'id': 'printer-1', 'name': 'Epson'},
        'state': 'connected',
        'error': null,
      });
      sink.success(<String, Object?>{
        'type': 'connectionState',
        'device': <String, String>{'id': 'printer-1', 'name': 'Epson'},
        'state': 'disconnected',
        'error': 'Link supervision timeout',
      });

      await Future<void>.delayed(Duration.zero);

      expect(adapterStates, <FluetoothAdapterState>[FluetoothAdapterState.on]);
      expect(connectionEvents, hasLength(2));
      expect(connectionEvents.first.state, FluetoothConnectionState.connected);
      expect(
          connectionEvents.last.state, FluetoothConnectionState.disconnected);
      expect(connectionEvents.last.errorMessage, 'Link supervision timeout');

      await connSub.cancel();
      await adapterSub.cancel();
    });
  });
}
