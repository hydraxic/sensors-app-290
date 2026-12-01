import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'ble_commands.dart';
import 'ble_transport.dart';
import 'bluetooth_models.dart';
import 'bluetooth_transport.dart';
import 'classic_transport.dart';

/// Singleton that owns the Bluetooth link with the external device.
///
/// It hides the differences between the two transports — BLE and Bluetooth
/// Classic — behind one API, and holds the command protocol that is the same
/// on both.
///
/// The observables exposed here (connection state, incoming data, scan
/// results…) belong to the *service*, not to the transport: their stream
/// identity is stable for the app's lifetime and [setMode] only re-points
/// them at the active transport. Widgets must be able to subscribe once and
/// keep listening through mode switches — the Commands and Data stream tabs
/// are kept alive by an IndexedStack and would otherwise stay bound to a
/// disposed transport and never see a connection made in the other mode.
///
/// Typical usage:
/// ```dart
/// final devices = DeviceService.instance;
/// await devices.ensurePermissions();
/// await devices.startScan();
/// // ... pick a RemoteDevice from devices.scanResults, then:
/// await devices.connect(device);
/// await devices.sendCommand(kCommands.first);
///
/// // data stream — returns the raw byte stream, use it however you want:
/// final stream = await devices.startDataStream();
/// final sub = stream.listen((bytes) => print(utf8.decode(bytes)));
/// ```
class DeviceService {
  DeviceService._() {
    _attach(_transport);
  }

  static final DeviceService instance = DeviceService._();

  BluetoothMode _mode = BluetoothMode.ble;
  late BluetoothTransport _transport = BleTransport();

  /// The mode the app is currently using.
  BluetoothMode get mode => _mode;

  /// The transport backing the current mode.
  BluetoothTransport get transport => _transport;

  // ---------------------------------------------------------- streams ---

  /// App-level streams, re-broadcast from whichever transport is active.
  ///
  /// Broadcast (multi-listener) so every tab can watch at once, and open for
  /// the app's lifetime so subscriptions survive mode switches.
  final StreamController<LinkState> _connectionStateController =
      StreamController<LinkState>.broadcast();
  final StreamController<List<int>> _incomingController =
      StreamController<List<int>>.broadcast();
  final StreamController<List<RemoteDevice>> _scanResultsController =
      StreamController<List<RemoteDevice>>.broadcast();
  final StreamController<bool> _scanningController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _adapterController =
      StreamController<bool>.broadcast();

  StreamSubscription<LinkState>? _stateSubscription;
  StreamSubscription<List<int>>? _incomingSubscription;
  StreamSubscription<List<RemoteDevice>>? _scanResultsSubscription;
  StreamSubscription<bool>? _scanningSubscription;
  StreamSubscription<bool>? _adapterSubscription;

  /// Re-broadcasts [transport]'s streams through the service-level ones.
  ///
  /// Cancels any previous forwarding first, and must be paired with
  /// [_detach] before the transport is disposed, so its streams closing is
  /// not observed here. Each transport is attached exactly once, which is
  /// what lets the transports hand out single-subscription streams.
  void _attach(BluetoothTransport transport) {
    _detach();
    _stateSubscription =
        transport.connectionState.listen(_connectionStateController.add);
    _incomingSubscription =
        transport.incomingData.listen(_incomingController.add);
    _scanResultsSubscription =
        transport.scanResults.listen(_scanResultsController.add);
    _scanningSubscription = transport.isScanning.listen(_scanningController.add);
    _adapterSubscription =
        transport.adapterAvailable.listen(_adapterController.add);
  }

  /// Stops forwarding from the active transport.
  void _detach() {
    _stateSubscription?.cancel();
    _incomingSubscription?.cancel();
    _scanResultsSubscription?.cancel();
    _scanningSubscription?.cancel();
    _adapterSubscription?.cancel();
    _stateSubscription = null;
    _incomingSubscription = null;
    _scanResultsSubscription = null;
    _scanningSubscription = null;
    _adapterSubscription = null;
  }

  // ---------------------------------------------------------- switching ---

  /// Switches between BLE and Bluetooth Classic.
  ///
  /// Any active connection is closed first. Throws if [mode] cannot be used
  /// on this platform — check [BluetoothMode.isSupportedOnPlatform] first.
  Future<void> setMode(BluetoothMode mode) async {
    if (mode == _mode) return;
    if (!mode.isSupportedOnPlatform) {
      throw UnsupportedError(
        'Bluetooth ${mode.label} is not supported on this platform.',
      );
    }
    // disconnect first so the UI (still listening through us) sees the link
    // go away
    await disconnect();
    // detach before dispose(): the transport closes its own streams there,
    // and nothing may forward after that
    _detach();
    await _transport.dispose();
    _mode = mode;
    _transport = mode == BluetoothMode.ble ? BleTransport() : ClassicTransport();
    _attach(_transport);
  }

  // ---------------------------------------------------------- permissions ---

  /// Requests the runtime permissions needed for scanning/connecting.
  ///
  /// The same set covers both transports: Android 12+ needs the Bluetooth
  /// runtime permissions, while Android 11 and below need fine location for
  /// discovery (both BLE and Classic).
  Future<bool> ensurePermissions() async {
    if (kIsWeb) return true;
    if (Platform.isAndroid) {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        // Required for scanning on Android 11 and lower (legacy permissions
        // are install-time there, so fine location is the runtime one).
        Permission.locationWhenInUse,
      ].request();
      final modern = (statuses[Permission.bluetoothScan]?.isGranted ?? false) &&
          (statuses[Permission.bluetoothConnect]?.isGranted ?? false);
      final legacy = statuses[Permission.locationWhenInUse]?.isGranted ?? false;
      return modern || legacy;
    }
    if (Platform.isIOS || Platform.isMacOS) {
      return (await Permission.bluetooth.request()).isGranted;
    }
    return true;
  }

  // -------------------------------------------------------------- adapter ---

  /// Whether the Bluetooth adapter is on and usable.
  Stream<bool> get adapterAvailable => _adapterController.stream;

  /// Whether a scan is currently running.
  Stream<bool> get isScanning => _scanningController.stream;

  /// Asks the system to turn the Bluetooth adapter on.
  Future<void> turnOn() => _transport.turnOn();

  // --------------------------------------------------------------- scan ---

  /// Devices found so far by the running scan.
  Stream<List<RemoteDevice>> get scanResults => _scanResultsController.stream;

  /// Starts scanning for devices.
  Future<void> startScan() => _transport.startScan();

  /// Stops a running scan.
  Future<void> stopScan() => _transport.stopScan();

  // ------------------------------------------------------------ pairing ---

  /// Devices already paired with this phone.
  Future<List<RemoteDevice>> bondedDevices() => _transport.bondedDevices();

  /// Pairs with the device identified by [deviceId].
  Future<bool> bond(String deviceId) => _transport.bond(deviceId);

  // ------------------------------------------------------------- connect ---

  /// State of the active connection.
  Stream<LinkState> get connectionState => _connectionStateController.stream;

  /// Details of the active connection, or null when nothing is connected.
  ConnectionDetails? get connectionDetails => _transport.connectionDetails;

  /// Connects to [device].
  Future<void> connect(RemoteDevice device) => _transport.connect(device);

  /// Disconnects from the current device, if any.
  Future<void> disconnect() => _transport.disconnect();

  // ------------------------------------------------------------ commands ---

  /// Raw bytes received from the device.
  Stream<List<int>> get incomingData => _incomingController.stream;

  /// Sends [command] to the device.
  Future<void> sendCommand(BleCommand command) =>
      _transport.sendBytes(command.bytes);

  /// Sends the two commands the device expects, in order — first
  /// [kStartCollectionCommand] ('START': begins data collection on the
  /// external app), then [kStartStreamCommand] ('RT_START': makes the
  /// device actually stream) — and returns the RAW byte stream of incoming
  /// data.
  ///
  /// The returned stream is the same object as [incomingData] — a broadcast
  /// stream — so subscribing to `incomingData` *before* calling this keeps
  /// the first packets the device emits from being dropped.
  ///
  /// ```dart
  /// final sub = DeviceService.instance.incomingData.listen(print);
  /// await DeviceService.instance.startDataStream();
  /// ```
  Future<Stream<List<int>>> startDataStream() async {
    await _transport.prepareStreaming();
    // order matters: start collection first, then start streaming
    await sendCommand(kStartCollectionCommand);
    await sendCommand(kStartStreamCommand);
    return _incomingController.stream;
  }

  /// Sends the "stop streaming" command and releases the streaming resources.
  Future<void> stopDataStream() async {
    try {
      await sendCommand(kStopStreamCommand);
    } finally {
      await _transport.finishStreaming();
    }
  }
}
