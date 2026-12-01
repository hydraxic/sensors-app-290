import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_blue_classic/flutter_blue_classic.dart';

import 'ble_constants.dart';
import 'bluetooth_models.dart';
import 'bluetooth_transport.dart';

/// Bluetooth Classic transport, backed by `flutter_blue_classic`.
///
/// The plugin opens an RFCOMM socket to the device, so there are no GATT
/// characteristics here: commands are written straight to the socket and
/// everything the device sends comes back over the same link.
///
/// The plugin has an Android implementation only — on other platforms every
/// call throws. Keep the mode selector from switching to this transport
/// there (see `BluetoothMode.isSupportedOnPlatform`).
class ClassicTransport implements BluetoothTransport {
  /// `usesFineLocation: false` matches this app's manifest, which caps
  /// ACCESS_FINE_LOCATION at API 30. On API 31+ the plugin asks for that
  /// permission only when the flag is true, and it can never be granted
  /// there — so the scan would be refused by the plugin's own check.
  ///
  /// On API 30 and below the plugin requests nothing at all and relies on
  /// the host manifest, which declares ACCESS_FINE_LOCATION. The app asks
  /// for it at runtime through `DeviceService.ensurePermissions()`.
  final FlutterBlueClassic _classic = FlutterBlueClassic(usesFineLocation: false);

  BluetoothConnection? _connection;

  /// Devices seen during the current scan, keyed by MAC address.
  final Map<String, RemoteDevice> _found = {};

  final StreamController<LinkState> _connectionStateController =
      StreamController<LinkState>.broadcast();
  final StreamController<List<RemoteDevice>> _scanResultsController =
      StreamController<List<RemoteDevice>>.broadcast();

  /// Re-broadcasts the socket input.
  ///
  /// `BluetoothConnection.input` is single-subscription, but two screens
  /// want to watch incoming data, so it is consumed here exactly once and
  /// republished on a broadcast stream.
  final StreamController<List<int>> _incomingController =
      StreamController<List<int>>.broadcast();
  StreamSubscription<Uint8List>? _inputSubscription;

  late final Stream<bool> _adapterAvailable = _classic.adapterState
      // 'unknown' means the state is not known yet — do not nag the user
      // about a radio we have not actually seen switched off.
      .map((state) =>
          state == BluetoothAdapterState.on ||
          state == BluetoothAdapterState.unknown ||
          state == BluetoothAdapterState.turningOn)
      .distinct();
  late final Stream<bool> _isScanning = _classic.isScanning;
  late final Stream<BluetoothDevice> _rawScanResults = _classic.scanResults;

  ClassicTransport() {
    // The plugin emits one device at a time; accumulate them so the UI gets
    // the same "list of everything found" shape as the BLE transport.
    _rawScanResults.listen(_onScanResult);
  }

  @override
  BluetoothMode get mode => BluetoothMode.classic;

  // ---------------------------------------------------------------- state --

  @override
  Stream<bool> get adapterAvailable => _adapterAvailable;

  @override
  Stream<bool> get isScanning => _isScanning;

  @override
  Stream<List<RemoteDevice>> get scanResults => _scanResultsController.stream;

  @override
  Stream<LinkState> get connectionState => _connectionStateController.stream;

  @override
  Stream<List<int>> get incomingData => _incomingController.stream;

  @override
  ConnectionDetails? get connectionDetails {
    final c = _connection;
    if (c == null || !c.isConnected) return null;
    return ConnectionDetails(
      id: c.address,
      name: _nameOf(c.address),
      serviceUuid: kClassicServiceUuid,
    );
  }

  /// The address of the connected device, or null when nothing is connected.
  String? get connectedAddress => _connection?.address;

  String _nameOf(String address) => _found[address]?.name ?? '';

  // --------------------------------------------------------------- scan ---

  @override
  Future<void> startScan() async {
    _classic.startScan();
  }

  @override
  Future<void> stopScan() async {
    _classic.stopScan();
  }

  /// Asks the system to turn the Bluetooth adapter on.
  @override
  Future<void> turnOn() async {
    await _classic.turnOn();
  }

  void _onScanResult(BluetoothDevice device) {
    _found[device.address] = RemoteDevice(
      id: device.address,
      name: device.alias ?? device.name ?? '',
      rssi: device.rssi,
      isBonded: device.bondState == BluetoothBondState.bonded,
    );
    if (_scanResultsController.isClosed) return;
    _scanResultsController.add(_sorted());
  }

  List<RemoteDevice> _sorted() {
    final list = _found.values.toList()
      // strongest signal first
      ..sort((a, b) => (b.rssi ?? -999).compareTo(a.rssi ?? -999));
    return list;
  }

  // ------------------------------------------------------------ pairing ---

  /// Devices already paired with this phone.
  @override
  Future<List<RemoteDevice>> bondedDevices() async {
    final devices = await _classic.bondedDevices ?? const <BluetoothDevice>[];
    return devices.map((d) {
      final remote = RemoteDevice(
        id: d.address,
        name: d.alias ?? d.name ?? '',
        rssi: d.rssi,
        isBonded: true,
      );
      _found[d.address] = remote;
      return remote;
    }).toList();
  }

  /// Starts pairing with the device at [deviceId].
  ///
  /// The plugin reports whether the bond was *started*, not whether it
  /// completed — the system may still show a pairing prompt.
  @override
  Future<bool> bond(String deviceId) => _classic.bondDevice(deviceId);

  // ------------------------------------------------------------ connect ---

  /// Connects to [device] over RFCOMM.
  @override
  Future<void> connect(RemoteDevice device) async {
    await stopScan();
    _connectionStateController.add(LinkState.connecting);
    try {
      final connection = await _classic.connect(
        device.id,
        uuid: kClassicServiceUuid,
      );
      if (connection == null || !connection.isConnected) {
        throw StateError('Could not open a link to ${device.displayName}');
      }
      _connection = connection;

      // Consume the socket input exactly once and republish it.
      await _inputSubscription?.cancel();
      _inputSubscription = connection.input?.listen(
        _incomingController.add,
        onDone: () {
          // the remote closed the link
          if (!_connectionStateController.isClosed) {
            _connectionStateController.add(LinkState.disconnected);
          }
        },
        onError: (Object error) {
          if (!_connectionStateController.isClosed) {
            _connectionStateController.add(LinkState.disconnected);
          }
        },
      );

      // Remember the display name for the connected card.
      _found[device.id] = device;
      _connectionStateController.add(LinkState.connected);
    } catch (_) {
      _connectionStateController.add(LinkState.disconnected);
      rethrow;
    }
  }

  /// Closes the socket, if one is open.
  @override
  Future<void> disconnect() async {
    final c = _connection;
    _connection = null;
    _connectionStateController.add(LinkState.disconnecting);
    await _inputSubscription?.cancel();
    _inputSubscription = null;
    if (c != null) {
      await c.finish();
    }
    _connectionStateController.add(LinkState.disconnected);
  }

  // ----------------------------------------------------------------- io ---

  /// Writes [bytes] to the socket and waits for them to go out.
  @override
  Future<void> sendBytes(List<int> bytes) async {
    final c = _connection;
    if (c == null || !c.isConnected) {
      throw StateError('Not connected — connect to a device first.');
    }
    c.output.add(Uint8List.fromList(bytes));
    await c.output.allSent;
  }

  /// The RFCOMM socket is bidirectional, so there is nothing to set up.
  @override
  Future<void> prepareStreaming() async {}

  /// Nothing to tear down — the socket stays open.
  @override
  Future<void> finishStreaming() async {}

  @override
  Future<void> dispose() async {
    await _inputSubscription?.cancel();
    _inputSubscription = null;
    final c = _connection;
    _connection = null;
    if (c != null) {
      await c.finish();
    }
    await _connectionStateController.close();
    await _scanResultsController.close();
    await _incomingController.close();
  }
}
