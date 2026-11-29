import 'dart:async';

import 'package:fluetooth_plus/fluetooth_plus.dart';
import 'package:fluetooth_plus_example/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _MockFluetoothPlatform extends FluetoothPlatform
    with MockPlatformInterfaceMixin {
  final StreamController<FluetoothEvent> eventController =
      StreamController<FluetoothEvent>.broadcast();

  List<FluetoothDevice> available = <FluetoothDevice>[
    const FluetoothDevice(id: 'AA:BB:CC:DD:EE:01', name: 'Kitchen Printer'),
  ];
  final Set<String> connectedIds = <String>{};
  final List<List<int>> sentPayloads = <List<int>>[];

  @override
  Future<bool> get isAvailable async => true;

  @override
  Future<bool> hasPermissions() async => true;

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<List<FluetoothDevice>> getAvailableDevices({
    Duration scanDuration = const Duration(seconds: 3),
  }) async {
    return available;
  }

  @override
  Future<FluetoothDevice> connect(
    String deviceId, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    connectedIds.add(deviceId);
    final FluetoothDevice device =
        available.firstWhere((FluetoothDevice d) => d.id == deviceId);
    eventController.add(
      FluetoothConnectionEvent(
        device: device,
        state: FluetoothConnectionState.connected,
      ),
    );
    return device;
  }

  @override
  Future<bool> isConnected(String deviceId) async =>
      connectedIds.contains(deviceId);

  @override
  Future<List<FluetoothDevice>> getConnectedDevices() async {
    return available
        .where((FluetoothDevice d) => connectedIds.contains(d.id))
        .toList();
  }

  @override
  Future<void> sendBytes(
    List<int> bytes,
    String deviceId, {
    int? chunkSize,
    Duration chunkDelay = Duration.zero,
  }) async {
    sentPayloads.add(bytes);
  }

  @override
  Future<void> disconnectDevice(String deviceId) async {
    connectedIds.remove(deviceId);
  }

  @override
  Future<void> disconnect() async {
    connectedIds.clear();
  }

  @override
  Stream<FluetoothEvent> get events => eventController.stream;
}

void main() {
  late FluetoothPlatform previousPlatform;
  late _MockFluetoothPlatform mockPlatform;

  setUp(() {
    previousPlatform = FluetoothPlatform.instance;
    mockPlatform = _MockFluetoothPlatform();
    FluetoothPlatform.instance = mockPlatform;
  });

  tearDown(() async {
    await mockPlatform.eventController.close();
    FluetoothPlatform.instance = previousPlatform;
  });

  testWidgets('discovers printer, connects, and sends ESC/POS receipt bytes',
      (WidgetTester tester) async {
    await tester.pumpWidget(const FluetoothExampleApp());
    await tester.pumpAndSettle();

    expect(find.text('Kitchen Printer'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);

    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Disconnect'), findsOneWidget);
    expect(find.text('Print (1)'), findsOneWidget);

    await tester.tap(find.text('Print (1)'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ListTile, 'Kitchen Printer').last);
    await tester.pumpAndSettle();

    expect(mockPlatform.sentPayloads, hasLength(1));
    expect(mockPlatform.sentPayloads.single, isNotEmpty);
  });
}
