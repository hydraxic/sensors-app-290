import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Records the incoming BLE data stream to a timestamped text file in the
/// app's documents directory, so a streaming session can be saved and
/// reviewed later.
///
/// Usage:
/// ```dart
/// final recorder = StreamRecorder();
/// final file = await recorder.start();
/// recorder.add(bytes); // for every packet received
/// await recorder.stop(); // flush + close, returns the file written
/// ```
class StreamRecorder {
  IOSink? _sink;
  File? _file;

  /// File the current recording is written to (null when not recording).
  File? get file => _file;

  bool get isRecording => _sink != null;

  /// Opens a new timestamped file (e.g. `stream_20261121_143052.txt`) in the
  /// application documents directory and returns it.
  Future<File> start() async {
    await stop();
    final dir = await getApplicationDocumentsDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}'
        '_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    _file = File('${dir.path}/stream_$stamp.txt');
    _sink = _file!.openWrite(mode: FileMode.write);
    return _file!;
  }

  /// Appends one stream packet, decoded as UTF-8, to the file.
  void add(List<int> bytes) {
    _sink?.write(utf8.decode(bytes, allowMalformed: true));
  }

  /// Flushes and closes the file. Returns the file that was written, if any.
  Future<File?> stop() async {
    final sink = _sink;
    final file = _file;
    _sink = null;
    _file = null;
    if (sink != null) {
      await sink.flush();
      await sink.close();
    }
    return file;
  }
}
