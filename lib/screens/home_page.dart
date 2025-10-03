/*

// lib/screens/printer_screen.dart
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:esc_pos_utils/esc_pos_utils.dart';
import 'package:path_provider/path_provider.dart';

class PrinterScreen extends StatefulWidget {
  const PrinterScreen({super.key});
  @override
  State<PrinterScreen> createState() => _PrinterScreenState();
}

class _PrinterScreenState extends State<PrinterScreen> {
  final FlutterBluetoothSerial _bt = FlutterBluetoothSerial.instance;
  List<BluetoothDevice> _devices = [];
  BluetoothDevice? _selected;
  BluetoothConnection? _connection;
  bool _isConnecting = false;
  bool _isConnected = false;

  // SIMULATION toggle
  bool _simulatePrinter = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _requestPermissions();
    await _getBondedDevices();
  }

  Future<void> _requestPermissions() async {
    final statuses = await [
      Permission.location,
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();

    // you can inspect statuses and show UI if denied
    if (statuses[Permission.bluetoothConnect] != PermissionStatus.granted ||
        statuses[Permission.bluetoothScan] != PermissionStatus.granted) {
      // Not fatal here; scanning may still show bonded devices
    }
  }

  Future<void> _getBondedDevices() async {
    try {
      final List<BluetoothDevice> bonded = await _bt.getBondedDevices();
      if (!mounted) return;
      setState(() {
        _devices = bonded;
      });
    } catch (e) {
      _show('Failed to get bonded devices: $e');
    }
  }

  Future<void> _scanAndRefresh() async {
    setState(() {
      _isConnecting = true;
    });
    await _getBondedDevices();
    setState(() {
      _isConnecting = false;
    });
  }

  Future<void> _connect() async {
    if (_selected == null) {
      _show('Select a device first');
      return;
    }
    setState(() => _isConnecting = true);
    try {
      final conn = await BluetoothConnection.toAddress(_selected!.address!);
      _connection = conn;
      setState(() {
        _isConnected = true;
      });
      _show('Connected to ${_selected!.name ?? _selected!.address}');
      conn.input?.listen((Uint8List data) {
        // handle incoming data if any
      }).onDone(() {
        _show('Disconnected by remote');
        setState(() => _isConnected = false);
      });
    } catch (e) {
      _show('Connection error: $e');
      _connection = null;
    } finally {
      setState(() => _isConnecting = false);
    }
  }

  Future<void> _disconnect() async {
    try {
      await _connection?.close();
      _connection = null;
      setState(() => _isConnected = false);
      _show('Disconnected');
    } catch (e) {
      _show('Error disconnecting: $e');
    }
  }

  // -> Use this instead of _printSample directly
  Future<void> _printOrSimulate() async {
    // Build ESC/POS bytes
    final profile = await CapabilityProfile.load();
    final generator = Generator(PaperSize.mm58, profile);

    List<int> bytes = [];
    bytes += generator.text('Thermal Printer Demo', styles: const PosStyles(align: PosAlign.center, bold: true));
    bytes += generator.feed(1);
    bytes += generator.text('Hello from Flutter', styles: const PosStyles(align: PosAlign.center));
    bytes += generator.text('Printed via demo mode');
    bytes += generator.feed(2);
    bytes += generator.cut();

    final Uint8List data = Uint8List.fromList(bytes);

    if (_simulatePrinter || !_isConnected || _connection == null) {
      // Simulation: preview + save bytes
      await _showPreviewAndSave(bytes);
      return;
    }

    // Real printing path
    try {
      _connection!.output.add(data);
      await _connection!.output.allSent;
      _show('Print command sent');
    } catch (e) {
      _show('Print error: $e');
    }
  }

  Future<void> _showPreviewAndSave(List<int> bytes) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final filename = 'print_${DateTime.now().millisecondsSinceEpoch}.bin';
      final file = File('${dir.path}/$filename');
      await file.writeAsBytes(bytes, flush: true);

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Print Preview (Simulated)'),
          content: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Center(child: Text('Thermal Printer Demo', style: TextStyle(fontWeight: FontWeight.bold))),
              const SizedBox(height: 8),
              const Text('Hello from Flutter'),
              const Text('Printed via demo mode'),
              const SizedBox(height: 12),
              Text('Raw bytes saved to: ${file.path}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
        ),
      );
      _show('Preview shown, bytes saved to ${file.path}');
    } catch (e) {
      _show('Preview/save failed: $e');
    }
  }

  void _show(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _connection?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Thermal Printer Demo')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: DropdownButton<BluetoothDevice>(
                isExpanded: true,
                hint: const Text('Select bonded device'),
                value: _selected,
                items: _devices
                    .map((d) => DropdownMenuItem(value: d, child: Text(d.name ?? d.address ?? 'Unknown')))
                    .toList(),
                onChanged: (v) => setState(() => _selected = v),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _isConnecting ? null : _scanAndRefresh,
              child: _isConnecting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.refresh),
            ),
          ]),
          const SizedBox(height: 12),

          // Simulation toggle
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Text('Simulate printer:'),
            const SizedBox(width: 8),
            Switch(value: _simulatePrinter, onChanged: (v) => setState(() => _simulatePrinter = v)),
          ]),
          const SizedBox(height: 12),

          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            ElevatedButton.icon(
              icon: const Icon(Icons.bluetooth),
              label: Text(_isConnected ? 'Disconnect' : 'Connect'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _isConnected ? Colors.redAccent : Colors.green,
              ),
              onPressed: _isConnected ? _disconnect : _connect,
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.print),
              label: const Text('Print 2–3 lines'),
              onPressed: _printOrSimulate,
            ),
          ]),
          const SizedBox(height: 16),
          Text('Bonded devices: ${_devices.length}'),
        ]),
      ),
    );
  }
}
*/
// lib/screens/printer_screen.dart
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:esc_pos_utils/esc_pos_utils.dart';
import 'package:path_provider/path_provider.dart';

class PrinterScreen extends StatefulWidget {
  const PrinterScreen({super.key});
  @override
  State<PrinterScreen> createState() => _PrinterScreenState();
}

class _PrinterScreenState extends State<PrinterScreen> {
  final FlutterBluetoothSerial _bt = FlutterBluetoothSerial.instance;
  List<BluetoothDevice> _devices = [];
  BluetoothDevice? _selected;
  BluetoothConnection? _connection;
  bool _isConnecting = false;
  bool _isConnected = false;

  // SIMULATION toggle
  bool _simulatePrinter = false;

  // last saved file path (simulation)
  String? _lastSavedPath;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _requestPermissions();
    await _getBondedDevices();
  }

  Future<void> _requestPermissions() async {
    final statuses = await [
      Permission.location,
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();

    // Not fatal – we still attempt to list paired devices
    if (statuses[Permission.bluetoothConnect] != PermissionStatus.granted ||
        statuses[Permission.bluetoothScan] != PermissionStatus.granted) {
      // You might explain in UI that some actions require Bluetooth permissions
    }
  }

  Future<void> _getBondedDevices() async {
    try {
      final List<BluetoothDevice> bonded = await _bt.getBondedDevices();
      if (!mounted) return;
      setState(() {
        _devices = bonded;
      });
    } catch (e) {
      _show('Failed to get bonded devices: $e');
    }
  }

  Future<void> _scanAndRefresh() async {
    setState(() {
      _isConnecting = true;
    });
    await _getBondedDevices();
    setState(() {
      _isConnecting = false;
    });
  }

  Future<void> _connect() async {
    if (_selected == null) {
      _show('Select a device first');
      return;
    }
    setState(() => _isConnecting = true);
    try {
      final conn = await BluetoothConnection.toAddress(_selected!.address!);
      _connection = conn;
      setState(() {
        _isConnected = true;
      });
      _show('Connected to ${_selected!.name ?? _selected!.address}');
      conn.input?.listen((Uint8List data) {
        // handle incoming data if any
      }).onDone(() {
        _show('Disconnected by remote');
        setState(() => _isConnected = false);
      });
    } catch (e) {
      _show('Connection error: $e');
      _connection = null;
    } finally {
      setState(() => _isConnecting = false);
    }
  }

  Future<void> _disconnect() async {
    try {
      await _connection?.close();
      _connection = null;
      setState(() => _isConnected = false);
      _show('Disconnected');
    } catch (e) {
      _show('Error disconnecting: $e');
    }
  }

  Future<void> _printOrSimulate() async {
    // Build ESC/POS bytes
    final profile = await CapabilityProfile.load();
    final generator = Generator(PaperSize.mm58, profile);

    List<int> bytes = [];
    bytes += generator.text('Thermal Printer Demo', styles: const PosStyles(align: PosAlign.center, bold: true));
    bytes += generator.feed(1);
    bytes += generator.text('Hello from Flutter', styles: const PosStyles(align: PosAlign.center));
    bytes += generator.text('Printed via demo mode');
    bytes += generator.feed(2);
    bytes += generator.cut();

    final Uint8List data = Uint8List.fromList(bytes);

    if (_simulatePrinter || !_isConnected || _connection == null) {
      // Simulation: preview + save bytes
      await _showPreviewAndSave(bytes);
      return;
    }

    // Real printing path
    try {
      _connection!.output.add(data);
      await _connection!.output.allSent;
      _show('Print command sent');
    } catch (e) {
      _show('Print error: $e');
    }
  }

  Future<void> _showPreviewAndSave(List<int> bytes) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final filename = 'print_${DateTime.now().millisecondsSinceEpoch}.bin';
      final file = File('${dir.path}/$filename');
      await file.writeAsBytes(bytes, flush: true);
      _lastSavedPath = file.path;

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Print Preview (Simulated)'),
          content: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Center(child: Text('Thermal Printer Demo', style: TextStyle(fontWeight: FontWeight.bold))),
              const SizedBox(height: 8),
              const Text('Hello from Flutter'),
              const Text('Printed via demo mode'),
              const SizedBox(height: 12),
              Text('Raw bytes saved to: ${file.path}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
        ),
      );
      _show('Preview shown, bytes saved to ${file.path}');
    } catch (e) {
      _show('Preview/save failed: $e');
    }
  }

  void _show(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _connection?.dispose();
    super.dispose();
  }

  Widget _buildStatusCard(ThemeData theme) {
    final statusColor = _isConnected ? Colors.green : Colors.orange;
    final statusText = _isConnected ? 'Connected' : 'Disconnected';
    final deviceText = _isConnected ? (_selected?.name ?? _selected?.address ?? '') : '';

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14.0, horizontal: 16.0),
        child: Row(children: [
          // status dot
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor),
          ),
          const SizedBox(width: 12),
          // Make status & device text flexible so it can wrap/ellipsize
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(statusText, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              if (deviceText.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  deviceText,
                  style: theme.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ]),
          ),
          // refresh button stays at the end
          IconButton(
            tooltip: 'Refresh devices',
            onPressed: _isConnecting ? null : _scanAndRefresh,
            icon: _isConnecting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
          ),
        ]),
      ),
    );
  }

  Widget _buildDeviceSelector() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 12.0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Select bonded device', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(children: [
            // Use Flexible so dropdown can take available width and wrap if needed
            Flexible(
              child: DropdownButtonFormField<BluetoothDevice>(
                value: _selected,
                isExpanded: true,
                decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                hint: const Text('No device selected'),
                items: _devices
                    .map((d) => DropdownMenuItem(value: d, child: Text(d.name ?? d.address ?? 'Unknown', overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) => setState(() => _selected = v),
              ),
            ),
            const SizedBox(width: 10),
            // Keep refresh button constrained
            SizedBox(
              height: 44,
              width: 44,
              child: ElevatedButton(
                onPressed: _isConnecting ? null : _scanAndRefresh,
                style: ElevatedButton.styleFrom(padding: EdgeInsets.zero),
                child: _isConnecting ? const CircularProgressIndicator(strokeWidth: 2, color: Colors.white) : const Icon(Icons.bluetooth_searching),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _buildActions() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12.0, horizontal: 8.0),
        child: Column(children: [
          // Use Wrap so items flow to next line on narrow screens
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Simulation label + switch - keep compact and allow wrap
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('Simulate printer', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                SizedBox(
                  width: 60,
                  child: Switch(value: _simulatePrinter, onChanged: (v) => setState(() => _simulatePrinter = v)),
                ),
              ]),

              // Buttons group: use FittedBox to avoid overflowing
              FittedBox(
                child: Row(children: [
                  ElevatedButton.icon(
                    icon: Icon(_isConnected ? Icons.link_off : Icons.bluetooth),
                    label: Text(_isConnected ? 'Disconnect' : 'Connect'),
                    style: ElevatedButton.styleFrom(backgroundColor: _isConnected ? Colors.redAccent : Colors.green),
                    onPressed: _isConnected ? _disconnect : _connect,
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _printOrSimulate,
                    icon: const Icon(Icons.print),
                    label: const Text('Print 2–3 lines'),
                  ),
                ]),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_lastSavedPath != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Last saved: $_lastSavedPath', style: const TextStyle(fontSize: 12, color: Colors.grey), maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Thermal Printer Demo')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _buildStatusCard(theme),
            const SizedBox(height: 14),
            _buildDeviceSelector(),
            const SizedBox(height: 14),
            _buildActions(),
            const SizedBox(height: 18),
            Card(
              elevation: 1,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Device Info', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text('Bonded devices: ${_devices.length}'),
                  const SizedBox(height: 6),
                  Text('Selected: ${_selected?.name ?? _selected?.address ?? "None"}'),
                  const SizedBox(height: 6),
                  Text('Connection: ${_isConnected ? "Connected" : "Not connected"}'),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
