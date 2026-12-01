// ---------------------------------------------------------------------------
// BLE configuration — TEMPORARY placeholder values.
//
// Replace these with the UUIDs advertised by your BLE device (Arduino).
// Leave a UUID empty to auto-detect the characteristic by its properties:
// the first writable characteristic is used for commands, the first
// notifiable/indicating characteristic is used for the data stream.
// ---------------------------------------------------------------------------

/// UUID of the GATT service exposed by the external device.
/// e.g. '0000ffe0-0000-1000-8000-00805f9b34fb' (common on Arduino BLE modules
/// like the HM-10 / BLE shields).
const String kServiceUuid = '19B10000-E8F2-537E-4F6C-D104768A1214';

/// UUID of the characteristic used to WRITE commands to the device.
/// e.g. '0000ffe1-0000-1000-8000-00805f9b34fb'.
const String kWriteCharacteristicUuid = '19B10001-E8F2-537E-4F6C-D104768A1214';

/// UUID of the characteristic the device NOTIFIES on (data stream / responses).
/// e.g. '0000ffe1-0000-1000-8000-00805f9b34fb' or a separate notify char.
const String kNotifyCharacteristicUuid = '19B10002-E8F2-537E-4F6C-D104768A1214';

/// UUID of the RFCOMM service used for Bluetooth Classic (SPP) connections.
///
/// This is the well-known Serial Port Profile UUID, which is also the default
/// the `flutter_blue_classic` plugin uses. Replace it only if your device
/// exposes a different RFCOMM service.
const String kClassicServiceUuid = '00001101-0000-1000-8000-00805F9B34FB';

/// Command sent to the device to tell it to begin streaming data.
const String kStartStreamingCommand = 'RT_START';

/// Command sent to the device to tell it to stop streaming data.
const String kStopStreamingCommand = 'RT_STOP';
