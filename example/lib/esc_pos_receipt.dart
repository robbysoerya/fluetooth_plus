import 'dart:convert';
import 'dart:typed_data';

/// Minimal zero-dependency ESC/POS command builder for 58mm thermal printers.
Uint8List buildSampleEscPosReceipt({
  required String deviceName,
  required String deviceId,
}) {
  final BytesBuilder builder = BytesBuilder(copy: false);

  void cmd(List<int> bytes) => builder.add(bytes);
  void line([String text = '']) {
    builder.add(ascii.encode(text));
    builder.addByte(0x0A); // LF
  }

  String formatRow(String left, String right, {int width = 32}) {
    final int spaces = width - left.length - right.length;
    if (spaces <= 1) {
      return '$left $right';
    }
    return '$left${' ' * spaces}$right';
  }

  // Initialize printer (ESC @)
  cmd(<int>[0x1B, 0x40]);

  // Center align + bold header
  cmd(<int>[0x1B, 0x61, 0x01]);
  cmd(<int>[0x1B, 0x45, 0x01]);
  line('FLUETOOTH PLUS DEMO');
  cmd(<int>[0x1B, 0x45, 0x00]);
  line(deviceName.isEmpty ? 'Unnamed Printer' : deviceName);
  line(deviceId);
  line('--------------------------------');

  // Left align line items
  cmd(<int>[0x1B, 0x61, 0x00]);
  for (int i = 1; i <= 3; i++) {
    line(formatRow('Item #$i', '\$${(i * 4.50).toStringAsFixed(2)}'));
  }
  line('--------------------------------');
  cmd(<int>[0x1B, 0x45, 0x01]);
  line(formatRow('TOTAL', '\$27.00'));
  cmd(<int>[0x1B, 0x45, 0x00]);

  // Center footer, feed 3 lines, and partial cut (GS V 66 0)
  cmd(<int>[0x1B, 0x61, 0x01]);
  line('');
  line('Thank you!');
  cmd(<int>[0x1B, 0x64, 0x03]);
  cmd(<int>[0x1D, 0x56, 0x42, 0x00]);

  return builder.toBytes();
}
