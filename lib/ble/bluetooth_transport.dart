import 'bluetooth_models.dart';

/// A Bluetooth transport the app can drive — either BLE (flutter_blue_plus)
/// or Bluetooth Classic (flutter_blue_classic).
///
/// Both implementations expose the same neutral API so the UI never has to
/// import a Bluetooth package's own types.
abstract class BluetoothTransport {
  /// Which mode this transport implements.
  BluetoothMode get mode;

  // ----------------------------------------------------------- adapter ---

  /// Whether the Bluetooth adapter is currently on and usable.
  ///
  /// The returned stream keeps the same identity for the lifetime of the
  /// transport, so it can be handed straight to a `StreamBuilder`.
  Stream<bool> get adapterAvailable;

  /// Whether a scan is currently running.
  Stream<bool> get isScanning;

  /// Asks the system to turn the Bluetooth adapter on.
  Future<void> turnOn();

  // ---------------------------------------------------------- discovery ---

  /// Devices found so far by the running scan. Accumulates as the scan runs.
  Stream<List<RemoteDevice>> get scanResults;

  /// Starts a scan for devices.
  Future<void> startScan();

  /// Stops a running scan.
  Future<void> stopScan();

  // ------------------------------------------------------------ pairing ---

  /// Devices already paired with this phone.
  Future<List<RemoteDevice>> bondedDevices();

  /// Pairs with the device identified by [deviceId].
  Future<bool> bond(String deviceId);

  // --------------------------------------------------------------- link ---

  /// State of the active connection.
  Stream<LinkState> get connectionState;

  /// Details of the active connection, or null when nothing is connected.
  ConnectionDetails? get connectionDetails;

  /// Connects to [device] and prepares it for use.
  Future<void> connect(RemoteDevice device);

  /// Closes the active connection, if any.
  Future<void> disconnect();

  // ----------------------------------------------------------------- io ---

  /// Stream of bytes received from the device.
  ///
  /// Always non-null and always the same stream instance for the lifetime of
  /// the transport, so more than one listener can watch it at once.
  Stream<List<int>> get incomingData;

  /// Writes [bytes] to the device.
  Future<void> sendBytes(List<int> bytes);

  /// Readies the link for a data stream (BLE: enables notifications).
  Future<void> prepareStreaming();

  /// Releases the streaming resources (BLE: disables notifications).
  Future<void> finishStreaming();

  /// Releases every resource this transport holds. Called when the
  /// transport is discarded — e.g. when the user switches mode.
  Future<void> dispose();
}
