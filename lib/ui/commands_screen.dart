import 'dart:convert';

import 'package:flutter/material.dart';

import '../ble/ble_commands.dart';
import '../ble/bluetooth_models.dart';
import '../ble/device_service.dart';

/// Commands tab: sends the hard-coded commands from [kCommands] to the
/// connected device. Add new commands in `lib/ble/ble_commands.dart`.
class CommandsScreen extends StatefulWidget {
  const CommandsScreen({super.key});

  @override
  State<CommandsScreen> createState() => _CommandsScreenState();
}

class _CommandsScreenState extends State<CommandsScreen> {
  final _service = DeviceService.instance;

  Future<void> _send(BleCommand command) async {
    try {
      await _service.sendCommand(command);
      if (mounted) _snack('Sent "${command.label}" (${command.payload})');
    } catch (e) {
      if (mounted) _snack('Send failed: $e');
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Commands')),
      body: StreamBuilder<LinkState>(
        stream: _service.connectionState,
        initialData: LinkState.disconnected,
        builder: (context, snapshot) {
          final connected = snapshot.data == LinkState.connected;
          if (!connected) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Connect to a device on the Device tab first.'),
              ),
            );
          }
          return ListView(
            children: [
              // live preview of whatever the device sends back
              StreamBuilder<List<int>>(
                stream: _service.incomingData,
                builder: (context, snap) {
                  if (!snap.hasData) return const SizedBox.shrink();
                  final text = utf8.decode(snap.data!, allowMalformed: true);
                  return ListTile(
                    leading: const Icon(Icons.call_received),
                    title: const Text('Last received'),
                    subtitle: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
                  );
                },
              ),
              const Divider(height: 1),
              for (final command in kCommands)
                ListTile(
                  leading: const Icon(Icons.terminal),
                  title: Text(command.label),
                  subtitle: Text('payload: "${command.payload}"  (${command.bytes.length} bytes)'),
                  trailing: FilledButton(
                    onPressed: () => _send(command),
                    child: const Text('Send'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
