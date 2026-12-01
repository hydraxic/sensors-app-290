import 'dart:convert';

import 'ble_constants.dart';

/// A single command that can be sent to the BLE device.
class BleCommand {
  /// Unique identifier of the command (e.g. 'ping').
  final String id;

  /// Human-readable label shown in the UI.
  final String label;

  /// Raw payload sent over BLE. UTF-8 encoded when written.
  final String payload;

  const BleCommand({required this.id, required this.label, required this.payload});

  /// Payload as bytes, ready to be written to the characteristic.
  List<int> get bytes => utf8.encode(payload);

  @override
  String toString() => 'BleCommand($id: "$payload")';
}

/// Command that tells the external app to begin data collection.
///
/// Must be sent BEFORE [kStartStreamCommand]: collection has to be running
/// on the external app before the device will stream any data.
const BleCommand kStartCollectionCommand = BleCommand(
  id: 'start_collection',
  label: 'Start Data Collection',
  payload: 'START',
);

/// Command that tells the external device to begin streaming data.
const BleCommand kStartStreamCommand = BleCommand(
  id: 'start_stream',
  label: 'Start data stream',
  payload: kStartStreamingCommand,
);

/// Command that tells the external device to stop streaming data.
const BleCommand kStopStreamCommand = BleCommand(
  id: 'stop_stream',
  label: 'Stop data stream',
  payload: kStopStreamingCommand,
);

/// Hard-coded commands the app can send to the BLE device.
///
/// To add a new command, just append another [BleCommand] to this list —
/// the Commands tab picks it up automatically.
const List<BleCommand> kCommands = [
  kStartCollectionCommand,
  BleCommand(id: 'stop_collection', label: 'Stop Data Collection', payload: 'STOP'),
  kStartStreamCommand,
  kStopStreamCommand,
];
