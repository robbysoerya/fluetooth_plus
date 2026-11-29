/// Models representing a discovered or connected Bluetooth device.
class FluetoothDevice {
  const FluetoothDevice({
    required this.id,
    required this.name,
  });

  /// Platform-specific device identifier:
  /// - MAC address on Android (e.g. `00:11:22:33:44:55`).
  /// - Peripheral UUID string on iOS.
  final String id;

  /// Human-readable Bluetooth device name (may be empty if unnamed).
  final String name;

  factory FluetoothDevice.fromMap(Map<Object?, Object?> map) {
    final Object? rawId = map['id'];
    if (rawId is! String || rawId.isEmpty) {
      throw FormatException(
        'Invalid FluetoothDevice map: missing non-empty "id" in $map',
      );
    }
    final Object? rawName = map['name'];
    return FluetoothDevice(
      id: rawId,
      name: rawName is String ? rawName : '',
    );
  }

  Map<String, String> toMap() {
    return <String, String>{
      'id': id,
      'name': name,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FluetoothDevice && other.id == id && other.name == name;
  }

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'FluetoothDevice(id: $id, name: $name)';
}
