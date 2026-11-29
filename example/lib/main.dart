import 'dart:async';
import 'dart:typed_data';

import 'package:fluetooth_plus/fluetooth_plus.dart';
import 'package:flutter/material.dart';

import 'esc_pos_receipt.dart';

void main() {
  runApp(const FluetoothExampleApp());
}

class FluetoothExampleApp extends StatelessWidget {
  const FluetoothExampleApp({super.key, this.fluetooth});

  final Fluetooth? fluetooth;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fluetooth Plus Demo',
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: PrinterDashboardPage(fluetooth: fluetooth ?? Fluetooth.instance),
    );
  }
}

class PrinterDashboardPage extends StatefulWidget {
  const PrinterDashboardPage({
    super.key,
    required this.fluetooth,
  });

  final Fluetooth fluetooth;

  @override
  State<PrinterDashboardPage> createState() => _PrinterDashboardPageState();
}

class _PrinterDashboardPageState extends State<PrinterDashboardPage> {
  StreamSubscription<FluetoothEvent>? _eventSub;

  bool _isScanning = false;
  bool _isPrinting = false;
  bool _isAdapterAvailable = false;
  bool _permissionDenied = false;

  final Set<String> _busyDeviceIds = <String>{};
  List<FluetoothDevice> _availableDevices = const <FluetoothDevice>[];
  final Map<String, FluetoothDevice> _connectedById =
      <String, FluetoothDevice>{};

  @override
  void initState() {
    super.initState();
    _subscribeEvents();
    unawaited(_initialize());
  }

  @override
  void dispose() {
    unawaited(_eventSub?.cancel());
    unawaited(widget.fluetooth.disconnect());
    super.dispose();
  }

  void _subscribeEvents() {
    try {
      _eventSub = widget.fluetooth.events.listen((FluetoothEvent event) {
        if (!mounted) return;
        switch (event) {
          case FluetoothAdapterStateEvent(:final state):
            setState(() {
              _isAdapterAvailable = state == FluetoothAdapterState.on;
              if (!_isAdapterAvailable) {
                _connectedById.clear();
              }
            });
          case FluetoothConnectionEvent(
              :final device,
              :final state,
              :final errorMessage,
            ):
            setState(() {
              if (state == FluetoothConnectionState.connected) {
                _connectedById[device.id] = device;
              } else if (state == FluetoothConnectionState.disconnected) {
                _connectedById.remove(device.id);
              }
            });
            if (errorMessage != null && errorMessage.isNotEmpty) {
              _showSnackBar(
                  '${device.name.isEmpty ? device.id : device.name}: $errorMessage');
            }
        }
      });
    } on UnsupportedError {
      // Running in an environment without Bluetooth support.
    }
  }

  Future<void> _initialize() async {
    try {
      final bool available = await widget.fluetooth.isAvailable;
      if (!mounted) return;
      setState(() => _isAdapterAvailable = available);
      await _refreshDevices();
    } catch (error) {
      _handleError(error);
    }
  }

  Future<void> _refreshDevices() async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _permissionDenied = false;
    });

    try {
      final List<FluetoothDevice> discovered =
          await widget.fluetooth.getAvailableDevices();
      final List<FluetoothDevice> connected =
          await widget.fluetooth.getConnectedDevices();
      if (!mounted) return;
      setState(() {
        _availableDevices = discovered;
        _connectedById
          ..clear()
          ..addEntries(
            connected.map(
              (FluetoothDevice d) => MapEntry<String, FluetoothDevice>(d.id, d),
            ),
          );
      });
    } on FluetoothException catch (error) {
      if (error.code == FluetoothErrorCode.permissionDenied && mounted) {
        setState(() => _permissionDenied = true);
      }
      _handleError(error);
    } catch (error) {
      _handleError(error);
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  Future<void> _toggleConnection(FluetoothDevice device) async {
    if (_busyDeviceIds.contains(device.id)) return;
    setState(() => _busyDeviceIds.add(device.id));

    try {
      if (_connectedById.containsKey(device.id)) {
        await widget.fluetooth.disconnectDevice(device.id);
        if (mounted) {
          setState(() => _connectedById.remove(device.id));
        }
      } else {
        final FluetoothDevice connected =
            await widget.fluetooth.connect(device.id);
        if (mounted) {
          setState(() => _connectedById[connected.id] = connected);
        }
      }
    } catch (error) {
      _handleError(error);
    } finally {
      if (mounted) {
        setState(() => _busyDeviceIds.remove(device.id));
      }
    }
  }

  Future<void> _printToDevices(List<FluetoothDevice> targets) async {
    if (_isPrinting || targets.isEmpty) return;
    setState(() => _isPrinting = true);

    try {
      for (final FluetoothDevice device in targets) {
        final Uint8List bytes = buildSampleEscPosReceipt(
          deviceName: device.name,
          deviceId: device.id,
        );
        await widget.fluetooth.sendBytes(bytes, device.id);
      }
      _showSnackBar('Sent receipt to ${targets.length} printer(s).');
    } catch (error) {
      _handleError(error);
    } finally {
      if (mounted) {
        setState(() => _isPrinting = false);
      }
    }
  }

  Future<void> _showPrintSheet() async {
    final List<FluetoothDevice> connected = _connectedById.values.toList();
    if (connected.isEmpty) return;

    await showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const ListTile(
                title: Text(
                  'Select Target Printer',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              ...connected.map((FluetoothDevice device) {
                return ListTile(
                  leading: const Icon(Icons.print_outlined),
                  title: Text(
                      device.name.isEmpty ? 'Unnamed Device' : device.name),
                  subtitle: Text(device.id),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_printToDevices(<FluetoothDevice>[device]));
                  },
                );
              }),
              if (connected.length > 1)
                ListTile(
                  leading: const Icon(Icons.print),
                  title: Text('Print to All (${connected.length} printers)'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_printToDevices(connected));
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  void _handleError(Object error) {
    final String message = switch (error) {
      FluetoothException(:final message) => message,
      _ => error.toString(),
    };
    _showSnackBar(message);
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final bool hasConnected = _connectedById.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fluetooth Plus'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Chip(
              avatar: Icon(
                _isAdapterAvailable
                    ? Icons.bluetooth_connected
                    : Icons.bluetooth_disabled,
                size: 16,
              ),
              label: Text(_isAdapterAvailable ? 'BT On' : 'BT Off'),
            ),
          ),
          IconButton(
            tooltip: 'Refresh devices',
            onPressed: _isScanning ? null : _refreshDevices,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: hasConnected
          ? FloatingActionButton.extended(
              onPressed: _isPrinting ? null : _showPrintSheet,
              icon: _isPrinting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print),
              label: Text('Print (${_connectedById.length})'),
            )
          : null,
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isScanning && _availableDevices.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_permissionDenied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Bluetooth permission is required to discover and connect to printers.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  final bool granted =
                      await widget.fluetooth.requestPermissions();
                  if (granted) {
                    await _refreshDevices();
                  }
                },
                icon: const Icon(Icons.security),
                label: const Text('Grant Permission'),
              ),
            ],
          ),
        ),
      );
    }

    if (_availableDevices.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.bluetooth_searching, size: 48),
              const SizedBox(height: 12),
              const Text(
                'No Bluetooth devices found.\n'
                'On Android, pair your printer in system settings first.\n'
                'On iOS, power on your BLE printer and tap Scan.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _isScanning ? null : _refreshDevices,
                icon: const Icon(Icons.search),
                label: const Text('Scan Devices'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: _availableDevices.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext context, int index) {
        final FluetoothDevice device = _availableDevices[index];
        final bool isConnected = _connectedById.containsKey(device.id);
        final bool isBusy = _busyDeviceIds.contains(device.id);
        final String displayName =
            device.name.trim().isEmpty ? 'Unnamed Device' : device.name;

        return ListTile(
          leading: Icon(
            isConnected ? Icons.print : Icons.bluetooth,
            color: isConnected ? Theme.of(context).colorScheme.primary : null,
          ),
          title: Text(displayName),
          subtitle: Text(device.id),
          trailing: isBusy
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonal(
                  onPressed: () => _toggleConnection(device),
                  child: Text(isConnected ? 'Disconnect' : 'Connect'),
                ),
        );
      },
    );
  }
}
