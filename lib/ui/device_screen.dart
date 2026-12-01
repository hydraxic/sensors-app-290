import 'package:flutter/material.dart';

import '../ble/bluetooth_models.dart';
import '../ble/device_service.dart';

/// Pairing screen: choose a Bluetooth mode, find a device, connect.
class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  final _service = DeviceService.instance;

  String? _busyMessage;
  List<RemoteDevice> _bonded = const [];

  @override
  void initState() {
    super.initState();
    if (_service.mode == BluetoothMode.classic) {
      _loadBonded();
    }
  }

  Future<void> _setMode(BluetoothMode mode) async {
    if (mode == _service.mode) return;
    if (!mode.isSupportedOnPlatform) {
      _snack('Bluetooth ${mode.label} is only supported on Android');
      // rebuild so the selector snaps back to the mode that is actually in use
      setState(() {});
      return;
    }
    setState(() => _busyMessage = 'Switching to ${mode.label}…');
    try {
      await _service.setMode(mode);
      if (mode == BluetoothMode.classic) {
        await _loadBonded();
      } else if (mounted) {
        setState(() => _bonded = const []);
      }
    } catch (e) {
      if (mounted) _snack('Could not switch to ${mode.label}: $e');
    } finally {
      if (mounted) setState(() => _busyMessage = null);
    }
  }

  Future<void> _loadBonded() async {
    try {
      final devices = await _service.bondedDevices();
      if (mounted) setState(() => _bonded = devices);
    } catch (e) {
      if (mounted) _snack('Could not list paired devices: $e');
    }
  }

  Future<void> _toggleScan(bool scanning) async {
    try {
      if (scanning) {
        await _service.stopScan();
      } else {
        final granted = await _service.ensurePermissions();
        if (!granted && mounted) {
          _snack('Bluetooth permissions were not granted');
          return;
        }
        await _service.startScan();
      }
    } catch (e) {
      if (mounted) _snack('Scan failed: $e');
    }
  }

  Future<void> _connect(RemoteDevice device) async {
    setState(() => _busyMessage = 'Connecting to ${device.displayName}…');
    try {
      final granted = await _service.ensurePermissions();
      if (!granted && mounted) {
        _snack('Bluetooth permissions were not granted');
        return;
      }
      await _service.connect(device);
      if (mounted) _snack('Connected to ${device.displayName}');
    } catch (e) {
      if (mounted) _snack('Connect failed: $e');
    } finally {
      if (mounted) setState(() => _busyMessage = null);
    }
  }

  Future<void> _pair(RemoteDevice device) async {
    try {
      final started = await _service.bond(device.id);
      if (!mounted) return;
      _snack(
        started
            ? 'Pairing requested for ${device.displayName} — accept the system prompt'
            : 'Could not start pairing with ${device.displayName}',
      );
      await _loadBonded();
    } catch (e) {
      if (mounted) _snack('Pairing failed: $e');
    }
  }

  Future<void> _disconnect() async {
    try {
      await _service.disconnect();
      if (mounted) _snack('Disconnected');
    } catch (e) {
      if (mounted) _snack('Disconnect failed: $e');
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bluetooth Device')),
      body: Column(
        children: [
          _ModeSelector(service: _service, onChanged: _setMode),
          _AdapterBanner(service: _service),
          StreamBuilder<LinkState>(
            stream: _service.connectionState,
            initialData: LinkState.disconnected,
            builder: (context, snapshot) {
              final connected = snapshot.data == LinkState.connected;
              return connected
                  ? _ConnectedCard(service: _service, onDisconnect: _disconnect)
                  : const SizedBox.shrink();
            },
          ),
          if (_busyMessage != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_busyMessage!)),
                ],
              ),
            ),
          _ScanControls(service: _service, onToggle: _toggleScan),
          if (_service.mode == BluetoothMode.classic && _bonded.isNotEmpty)
            _BondedDevices(devices: _bonded, onConnect: _connect),
          Expanded(
            child: _ScanResultsList(
              service: _service,
              onConnect: _connect,
              onPair: _pair,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lets the user pick BLE or Bluetooth Classic for scanning and connecting.
class _ModeSelector extends StatelessWidget {
  final DeviceService service;
  final Future<void> Function(BluetoothMode) onChanged;

  const _ModeSelector({required this.service, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final mode = service.mode;
    final classicUnavailable =
        !BluetoothMode.classic.isSupportedOnPlatform;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<BluetoothMode>(
              segments: const [
                ButtonSegment(
                  value: BluetoothMode.ble,
                  icon: Icon(Icons.bluetooth),
                  label: Text('BLE'),
                ),
                ButtonSegment(
                  value: BluetoothMode.classic,
                  icon: Icon(Icons.cable),
                  label: Text('Classic'),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (selection) {
                if (selection.isEmpty) return;
                onChanged(selection.first);
              },
            ),
          ),
          const SizedBox(height: 4),
          Text(
            classicUnavailable
                ? '${mode.description} · Bluetooth Classic is only supported on Android.'
                : mode.description,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _AdapterBanner extends StatelessWidget {
  final DeviceService service;
  const _AdapterBanner({required this.service});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: service.adapterAvailable,
      initialData: true,
      builder: (context, snapshot) {
        final available = snapshot.data ?? true;
        if (available) return const SizedBox.shrink();
        return MaterialBanner(
          backgroundColor: Theme.of(context).colorScheme.errorContainer,
          content: const Text('Bluetooth is off or unavailable — turn it on to scan for devices.'),
          actions: [
            TextButton(
              onPressed: () async {
                try {
                  await service.turnOn();
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Could not turn on Bluetooth: $e')),
                    );
                  }
                }
              },
              child: const Text('Turn on'),
            ),
          ],
        );
      },
    );
  }
}

class _ConnectedCard extends StatelessWidget {
  final DeviceService service;
  final VoidCallback onDisconnect;
  const _ConnectedCard({required this.service, required this.onDisconnect});

  @override
  Widget build(BuildContext context) {
    final details = service.connectionDetails;
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bluetooth_connected, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    details == null
                        ? 'Connected'
                        : '${details.name.isEmpty ? details.id : details.name} (${details.id})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                FilledButton.tonal(onPressed: onDisconnect, child: const Text('Disconnect')),
              ],
            ),
            const SizedBox(height: 4),
            if (details == null)
              const Text('No details available.')
            else ...[
              // BLE reports the GATT characteristics in use.
              if (details.writeUuid != null || details.notifyUuid != null) ...[
                Text('Write char: ${details.writeUuid ?? 'not found'}'),
                Text('Notify char: ${details.notifyUuid ?? 'not found'}'),
              ],
              if (details.serviceUuid != null)
                Text('Service: ${details.serviceUuid}'),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScanControls extends StatelessWidget {
  final DeviceService service;
  final Future<void> Function(bool) onToggle;
  const _ScanControls({required this.service, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: service.isScanning,
      initialData: false,
      builder: (context, snapshot) {
        final scanning = snapshot.data ?? false;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => onToggle(scanning),
                  icon: Icon(scanning ? Icons.stop : Icons.radar),
                  label: Text(scanning ? 'Stop scan' : 'Scan for devices'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Already-paired devices — Bluetooth Classic links normally need pairing
/// before the device can be reached.
class _BondedDevices extends StatelessWidget {
  final List<RemoteDevice> devices;
  final Future<void> Function(RemoteDevice) onConnect;

  const _BondedDevices({required this.devices, required this.onConnect});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('Paired devices', style: Theme.of(context).textTheme.titleSmall),
        ),
        for (final d in devices)
          ListTile(
            dense: true,
            leading: const Icon(Icons.link),
            title: Text(d.displayName),
            subtitle: Text(d.id),
            trailing: OutlinedButton(
              onPressed: () => onConnect(d),
              child: const Text('Connect'),
            ),
          ),
        const Divider(height: 1),
      ],
    );
  }
}

class _ScanResultsList extends StatelessWidget {
  final DeviceService service;
  final Future<void> Function(RemoteDevice) onConnect;
  final Future<void> Function(RemoteDevice) onPair;

  const _ScanResultsList({
    required this.service,
    required this.onConnect,
    required this.onPair,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<RemoteDevice>>(
      stream: service.scanResults,
      initialData: const [],
      builder: (context, snapshot) {
        final results = snapshot.data ?? const <RemoteDevice>[];
        if (results.isEmpty) {
          return Center(
            child: Text(
              'No devices found yet — press "Scan for devices".',
              textAlign: TextAlign.center,
            ),
          );
        }
        final classic = service.mode == BluetoothMode.classic;
        return ListView.builder(
          itemCount: results.length,
          itemBuilder: (context, index) {
            final r = results[index];
            return ListTile(
              leading: Icon(
                r.isBonded ? Icons.link : Icons.memory,
                color: r.isBonded ? Colors.green : null,
              ),
              title: Text(r.displayName),
              subtitle: Text(
                '${r.id}${r.rssi == null ? '' : '  •  ${r.rssi} dBm'}'
                '${r.isBonded ? '  •  paired' : ''}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Classic links need the device paired first.
                  if (classic && !r.isBonded)
                    OutlinedButton(
                      onPressed: () => onPair(r),
                      child: const Text('Pair'),
                    ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => onConnect(r),
                    child: const Text('Connect'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
