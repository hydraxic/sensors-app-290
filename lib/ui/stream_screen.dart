import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../ble/bluetooth_models.dart';
import '../ble/device_service.dart';
import '../ble/stream_recorder.dart';

/// Data stream tab: sends the "start streaming" command and displays the
/// streamed data live. The raw stream is also available via
/// `DeviceService.instance.startDataStream()` for use anywhere else.
class StreamScreen extends StatefulWidget {
  const StreamScreen({super.key});

  @override
  State<StreamScreen> createState() => _StreamScreenState();
}

class _StreamScreenState extends State<StreamScreen> {
  static const int _maxLines = 500;

  final _service = DeviceService.instance;

  StreamSubscription<List<int>>? _subscription;
  StreamSubscription<LinkState>? _linkSubscription;
  bool _streaming = false;
  bool _saveToFile = false;
  StreamRecorder? _recorder;
  final List<String> _lines = [];
  String _partialLine = '';
  int _packets = 0;
  int _bytes = 0;

  @override
  void initState() {
    super.initState();
    // The service-level stream never ends, so the link dropping (e.g. the
    // user switched mode) is watched here instead of via the data stream.
    _linkSubscription = _service.connectionState.listen((state) {
      if (state != LinkState.disconnected || !_streaming) return;
      _subscription?.cancel();
      _subscription = null;
      if (mounted) setState(() => _streaming = false);
    });
  }

  Future<void> _start() async {
    try {
      // Subscribe *before* the start commands go out — the device can begin
      // sending the moment it hears them, and a broadcast stream drops what
      // arrives before the first listener attaches.
      _subscription = _service.incomingData.listen(
        _onData,
        onError: (e) => _snack('Stream error: $e'),
      );
      String? savePath;
      if (_saveToFile) {
        try {
          _recorder = StreamRecorder();
          savePath = (await _recorder!.start()).path;
        } catch (e) {
          _recorder = null;
          _snack('Save-to-file unavailable: $e — streaming without saving');
        }
      }
      // sends START (begin collection) then RT_START (begin streaming),
      // and enables notifications (BLE) along the way
      await _service.startDataStream();
      setState(() => _streaming = true);
      _snack(savePath == null ? 'Streaming started' : 'Streaming — saving to $savePath');
    } catch (e) {
      await _subscription?.cancel();
      _subscription = null;
      await _recorder?.stop();
      _recorder = null;
      _snack('Could not start streaming: $e');
    }
  }

  Future<void> _stop() async {
    try {
      await _service.stopDataStream();
    } catch (e) {
      _snack('Stop command failed: $e');
    }
    await _subscription?.cancel();
    _subscription = null;
    final saved = await _recorder?.stop();
    _recorder = null;
    setState(() {
      _streaming = false;
      if (_partialLine.isNotEmpty) {
        _lines.insert(0, _partialLine);
        _partialLine = '';
      }
    });
    _snack(saved == null ? 'Streaming stopped' : 'Streaming stopped — saved to ${saved.path}');
  }

  void _onData(List<int> bytes) {
    _packets += 1;
    _bytes += bytes.length;
    _recorder?.add(bytes);
    // notifications may split a line anywhere — buffer and split on newlines
    _partialLine += utf8.decode(bytes, allowMalformed: true);
    final parts = _partialLine.split('\n');
    _partialLine = parts.removeLast();
    if (parts.isEmpty) return;
    setState(() {
      for (final p in parts) {
        _lines.insert(0, p.trimRight());
        if (_lines.length > _maxLines) {
          _lines.removeLast();
        }
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _linkSubscription?.cancel();
    _recorder?.stop(); // fire-and-forget flush in case the tab is closed mid-stream
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Data stream')),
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
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _streaming ? null : _start,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Start streaming'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _streaming ? _stop : null,
                        icon: const Icon(Icons.stop),
                        label: const Text('Stop'),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Icon(Icons.save_alt_outlined, size: 18),
                    const SizedBox(width: 8),
                    const Text('Save to file'),
                    if (_recorder?.file case File f) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          f.path.split(RegExp(r'[\\/]')).last,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ),
                    ],
                    const Spacer(),
                    Switch(
                      value: _saveToFile,
                      onChanged: _streaming ? null : (v) => setState(() => _saveToFile = v),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(
                      _streaming ? Icons.circle : Icons.circle_outlined,
                      size: 12,
                      color: _streaming ? Colors.green : Colors.grey,
                    ),
                    const SizedBox(width: 4),
                    Text(_streaming ? 'streaming' : 'idle'),
                    const Spacer(),
                    Text('$_packets packets • $_bytes bytes'),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _lines.isEmpty && _partialLine.isEmpty
                    ? const Center(child: Text('No data yet — press "Start streaming".'))
                    : ListView.builder(
                        // _lines is newest-first; the partial line (if any) is newest of all
                        itemCount: _lines.length + (_partialLine.isEmpty ? 0 : 1),
                        itemBuilder: (context, index) {
                          final showPartial = _partialLine.isNotEmpty;
                          final text = index == 0 && showPartial
                              ? _partialLine
                              : _lines[index - (showPartial ? 1 : 0)];
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.chevron_right, size: 16),
                            title: Text(
                              text.isEmpty ? '(empty line)' : text,
                              style: const TextStyle(fontFamily: 'monospace'),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
