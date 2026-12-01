import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_constants.dart';
import 'bluetooth_models.dart';
import 'bluetooth_transport.dart';

/// BLE transport, backed by `flutter_blue_plus`.
///
/// Owns the GATT side of the connection: service discovery, the write
/// characteristic used for commands and the notify characteristic the device
/// streams data on.
class BleTransport implements BluetoothTransport {
  BluetoothDevice? _device;
  BluetoothCharacteristic? _writeCharacteristic;
  BluetoothCharacteristic? _notifyCharacteristic;

  /// Devices seen during the current scan, keyed by remote id, so a
  /// [RemoteDevice] handed back by the UI can be resolved to the real
  /// flutter_blue_plus device when connecting.
  final Map<String, BluetoothDevice> _known = {};

  final StreamController<LinkState> _connectionStateController =
      StreamController<LinkState>.broadcast();
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;

  /// Re-broadcasts the notify characteristic so several widgets can watch
  /// incoming data at once.
  final StreamController<List<int>> _incomingController =
      StreamController<List<int>>.broadcast();
  StreamSubscription<List<int>>? _notifySubscription;

  // Cached so the stream identity stays stable across rebuilds —
  // `FlutterBluePlus.adapterState` is an async generator and hands out a
  // fresh stream on every access.
  late final Stream<bool> _adapterAvailable = FlutterBluePlus.adapterState
      // 'unknown' means the state is not known yet — do not nag the user
      // about a radio we have not actually seen switched off.
      .map((state) =>
          state == BluetoothAdapterState.on ||
          state == BluetoothAdapterState.unknown ||
          state == BluetoothAdapterState.turningOn)
      .distinct();
  late final Stream<bool> _isScanning = FlutterBluePlus.isScanning;
  late final Stream<List<RemoteDevice>> _scanResults =
      FlutterBluePlus.scanResults.map(_toRemoteDevices);

  @override
  BluetoothMode get mode => BluetoothMode.ble;

  // ---------------------------------------------------------------- state --

  @override
  Stream<bool> get adapterAvailable => _adapterAvailable;

  @override
  Stream<bool> get isScanning => _isScanning;

  @override
  Stream<List<RemoteDevice>> get scanResults => _scanResults;

  @override
  Stream<LinkState> get connectionState => _connectionStateController.stream;

  @override
  Stream<List<int>> get incomingData => _incomingController.stream;

  @override
  ConnectionDetails? get connectionDetails {
    final d = _device;
    if (d == null) return null;
    return ConnectionDetails(
      id: d.remoteId.toString(),
      name: d.platformName,
      writeUuid: _writeCharacteristic?.uuid.toString(),
      notifyUuid: _notifyCharacteristic?.uuid.toString(),
      serviceUuid: kServiceUuid.isEmpty ? null : kServiceUuid,
    );
  }

  /// The write characteristic commands go to (null until connected).
  BluetoothCharacteristic? get writeCharacteristic => _writeCharacteristic;

  /// The characteristic the device notifies on (null until connected).
  BluetoothCharacteristic? get notifyCharacteristic => _notifyCharacteristic;

  // --------------------------------------------------------------- scan ---

  /// Starts scanning for BLE devices.
  ///
  /// If [kServiceUuid] is set, the scan is filtered to devices advertising
  /// it.
  @override
  Future<void> startScan() async {
    await FlutterBluePlus.startScan(
      withServices: kServiceUuid.isNotEmpty ? [Guid(kServiceUuid)] : const [],
      timeout: const Duration(seconds: 15),
    );
  }

  @override
  Future<void> stopScan() => FlutterBluePlus.stopScan();

  /// Asks the system to turn the Bluetooth adapter on.
  @override
  Future<void> turnOn() => FlutterBluePlus.turnOn();

  List<RemoteDevice> _toRemoteDevices(List<ScanResult> results) {
    final seen = <String, RemoteDevice>{};
    for (final r in results) {
      final id = r.device.remoteId.toString();
      _known[id] = r.device;
      final name = r.advertisementData.advName.isNotEmpty
          ? r.advertisementData.advName
          : r.device.platformName;
      seen[id] = RemoteDevice(id: id, name: name, rssi: r.rssi);
    }
    // strongest signal first
    return seen.values.toList()
      ..sort((a, b) => (b.rssi ?? -999).compareTo(a.rssi ?? -999));
  }

  // ------------------------------------------------------------ pairing ---

  /// BLE devices are paired through the OS, so there is nothing to list.
  @override
  Future<List<RemoteDevice>> bondedDevices() async => const [];

  /// BLE pairing is handled by the OS — nothing to do here.
  @override
  Future<bool> bond(String deviceId) async => false;

  // ------------------------------------------------------------ connect ---

  /// Connects to [device] and discovers its services/characteristics.
  @override
  Future<void> connect(RemoteDevice device) async {
    await stopScan();
    final target = _known[device.id];
    if (target == null) {
      throw StateError(
        'Device ${device.id} is no longer known — run a scan and pick it again.',
      );
    }
    _device = target;
    _connectionSubscription?.cancel();
    _connectionSubscription = target.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        // characteristics must be re-discovered after every reconnection
        _writeCharacteristic = null;
        _notifyCharacteristic = null;
      }
      _connectionStateController.add(_toLinkState(state));
    });
    if (!target.isConnected) {
      _connectionStateController.add(LinkState.connecting);
      // 'license' is required by the FlutterBluePlus License — nonprofit
      // covers personal/hobby use (this app). See the package LICENSE.md.
      await target.connect(license: License.nonprofit);
    }
    await _discoverCharacteristics();
  }

  /// Disconnects from the current device, if any.
  @override
  Future<void> disconnect() async {
    final d = _device;
    _device = null;
    _writeCharacteristic = null;
    _notifyCharacteristic = null;
    await _notifySubscription?.cancel();
    _notifySubscription = null;
    _connectionStateController.add(LinkState.disconnected);
    if (d != null) {
      await d.disconnect();
    }
  }

  Future<void> _discoverCharacteristics() async {
    final d = _device;
    if (d == null || d.isDisconnected) {
      throw StateError('Cannot discover services: device is not connected');
    }
    // Note: must call discoverServices() after every (re)connection.
    final services = await d.discoverServices();

    BluetoothService? service;
    if (kServiceUuid.isNotEmpty) {
      service = _find(
        services,
        (s) => s.uuid.toString().toLowerCase() == kServiceUuid.toLowerCase(),
      );
    }
    // Fallback: first service that actually has characteristics.
    service ??= _find(services, (s) => s.characteristics.isNotEmpty);
    if (service == null) {
      throw StateError('No GATT service with characteristics found on ${d.platformName}');
    }

    final chars = service.characteristics;

    if (kWriteCharacteristicUuid.isNotEmpty) {
      _writeCharacteristic = _find(
        chars,
        (c) => c.uuid.toString().toLowerCase() == kWriteCharacteristicUuid.toLowerCase(),
      );
    }
    // Fallback: first writable characteristic.
    _writeCharacteristic ??=
        _find(chars, (c) => c.properties.write || c.properties.writeWithoutResponse);

    if (kNotifyCharacteristicUuid.isNotEmpty) {
      _notifyCharacteristic = _find(
        chars,
        (c) => c.uuid.toString().toLowerCase() == kNotifyCharacteristicUuid.toLowerCase(),
      );
    }
    // Fallback: first notifiable/indicating characteristic.
    _notifyCharacteristic ??= _find(chars, (c) => c.properties.notify || c.properties.indicate);
  }

  static LinkState _toLinkState(BluetoothConnectionState state) {
    switch (state) {
      case BluetoothConnectionState.connected:
        return LinkState.connected;
      case BluetoothConnectionState.disconnected:
        return LinkState.disconnected;
    }
  }

  // ----------------------------------------------------------------- io ---

  /// Writes [bytes] to the write characteristic.
  @override
  Future<void> sendBytes(List<int> bytes) async {
    final c = _writeCharacteristic;
    if (c == null) {
      throw StateError(
        'No writable characteristic available — connect to a device first '
        '(set kWriteCharacteristicUuid or leave it empty to auto-detect one).',
      );
    }
    final withoutResponse = c.properties.writeWithoutResponse && !c.properties.write;
    await c.write(bytes, withoutResponse: withoutResponse);
  }

  /// Subscribes to the notify characteristic and turns notifications on.
  ///
  /// Subscribing happens *before* notifications are enabled so the first
  /// bytes the device sends are not missed.
  @override
  Future<void> prepareStreaming() async {
    final c = _notifyCharacteristic;
    if (c == null) {
      throw StateError(
        'No notifiable characteristic available — connect to a device first '
        '(set kNotifyCharacteristicUuid or leave it empty to auto-detect one).',
      );
    }
    await _notifySubscription?.cancel();
    _notifySubscription = c.lastValueStream.listen(_incomingController.add);
    await c.setNotifyValue(true);
  }

  /// Turns notifications off and stops listening.
  @override
  Future<void> finishStreaming() async {
    await _notifySubscription?.cancel();
    _notifySubscription = null;
    final c = _notifyCharacteristic;
    if (c != null && c.isNotifying) {
      await c.setNotifyValue(false);
    }
  }

  @override
  Future<void> dispose() async {
    await _notifySubscription?.cancel();
    _notifySubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    await _connectionStateController.close();
    await _incomingController.close();
  }

  // -------------------------------------------------------------- helpers --

  static T? _find<T>(Iterable<T> items, bool Function(T) test) {
    for (final item in items) {
      if (test(item)) return item;
    }
    return null;
  }
}
