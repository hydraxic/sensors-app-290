import 'package:flutter/foundation.dart';

/// Which Bluetooth technology the app should use for this session.
///
/// The two modes speak the same command protocol (see `ble_commands.dart`) —
/// only the way the device is found and reached differs.
enum BluetoothMode {
  ble('BLE', 'Bluetooth Low Energy'),
  classic('Classic', 'Bluetooth Classic (SPP)');

  const BluetoothMode(this.label, this.description);

  /// Short name shown on the mode selector.
  final String label;

  /// One-line explanation of what the mode talks.
  final String description;

  /// Whether this mode can actually be used on the current platform.
  ///
  /// `flutter_blue_classic` has an Android implementation only, so on every
  /// other platform the option is shown but refuses to activate.
  bool get isSupportedOnPlatform {
    switch (this) {
      case BluetoothMode.ble:
        return true;
      case BluetoothMode.classic:
        return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    }
  }
}

/// Transport-agnostic state of the link to the device.
enum LinkState { disconnected, connecting, connected, disconnecting }

/// A device seen by a scan, normalised across both Bluetooth packages.
///
/// [id] is the BLE remote id string or the Classic MAC address — it is the
/// key the transport uses to find the device again when connecting.
class RemoteDevice {
  final String id;

  /// Advertised name of the device — may be empty for unnamed peripherals.
  final String name;

  /// Signal strength in dBm, when the scan reported one.
  final int? rssi;

  /// Whether the device is already paired with this phone.
  final bool isBonded;

  const RemoteDevice({
    required this.id,
    required this.name,
    this.rssi,
    this.isBonded = false,
  });

  /// Name to show in the UI — falls back to the id for unnamed devices.
  String get displayName => name.isNotEmpty ? name : id;
}

/// Details of the active connection, for display on the device screen.
class ConnectionDetails {
  final String id;
  final String name;

  /// Characteristic commands are written to (BLE only).
  final String? writeUuid;

  /// Characteristic the device notifies on (BLE only).
  final String? notifyUuid;

  /// GATT service in use (BLE), or the RFCOMM service UUID (Classic).
  final String? serviceUuid;

  const ConnectionDetails({
    required this.id,
    required this.name,
    this.writeUuid,
    this.notifyUuid,
    this.serviceUuid,
  });
}
