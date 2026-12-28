import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class BlePermissionResult {
  final bool granted;
  final bool permanentlyDenied;
  final String message;

  const BlePermissionResult({
    required this.granted,
    this.permanentlyDenied = false,
    required this.message,
  });
}

class BleHardwareStatus {
  final bool supported;
  final bool bluetoothEnabled;
  final bool isAdvertising;
  final String platform;

  const BleHardwareStatus({
    required this.supported,
    required this.bluetoothEnabled,
    required this.isAdvertising,
    required this.platform,
  });
}

class ParsedBeaconIdentity {
  final String sessionCode;
  final String anchorId;

  const ParsedBeaconIdentity({
    required this.sessionCode,
    required this.anchorId,
  });
}

class ParsedAndroidTelemetry {
  final String anchorId;
  final double txPower;
  final double? pressureHpa;
  final int sequence;

  const ParsedAndroidTelemetry({
    required this.anchorId,
    required this.txPower,
    this.pressureHpa,
    required this.sequence,
  });
}

/// Cross-platform BLE Beacon Advertiser (Android BluetoothLeAdvertiser + iOS CBPeripheralManager)
/// and protocol codec for TopoSurvey 128-bit structured Service UUIDs.
///
/// Protocol format:
///   Service UUID: 70500000-SSSS-000R-8000-00805f9b34fb
///     - 70500000 : TopoSurvey magic prefix ('TP' = 0x5450 style unique namespace)
///     - SSSS     : 4-digit numeric Session Code (0000..9999) to isolate team phones
///     - 000R     : Anchor Role (0001=ANCHOR_A, 0002=ANCHOR_B, 0003=ANCHOR_C, 0004=ANCHOR_D)
///   Local Name (iOS fallback): `TP<SSSS><A|B|C|D>`  (e.g. TP1001A)
///   Scan Response Manufacturer Data (Android bonus, ID 0x5450):
///     [roleByte, txPowerInt8, pressureHi, pressureLo, seq]
class BleAdvertiserService {
  static const MethodChannel _channel =
      MethodChannel('com.toposurvey/ble_advertiser');

  static const int topoManufacturerId = 0x5450; // ASCII 'TP'
  static const String uuidPrefix = '70500000';
  static const String uuidSuffix = '8000-00805f9b34fb';

  bool _isAdvertising = false;
  bool get isAdvertising => _isAdvertising;

  // =========================================================================
  // PROTOCOL CODEC (100% pure Dart, unit-testable, cross Android <-> iOS)
  // =========================================================================

  static String normalizeSessionCode(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '1001';
    if (digits.length >= 4) return digits.substring(0, 4);
    return digits.padLeft(4, '0');
  }

  static int anchorIdToRoleInt(String anchorId) {
    switch (anchorId.toUpperCase()) {
      case 'ANCHOR_A':
        return 1;
      case 'ANCHOR_B':
        return 2;
      case 'ANCHOR_C':
        return 3;
      case 'ANCHOR_D':
        return 4;
      default:
        return 1;
    }
  }

  static String? roleIntToAnchorId(int role) {
    switch (role) {
      case 1:
        return 'ANCHOR_A';
      case 2:
        return 'ANCHOR_B';
      case 3:
        return 'ANCHOR_C';
      case 4:
        return 'ANCHOR_D';
      default:
        return null;
    }
  }

  static String anchorIdToLetter(String anchorId) {
    switch (anchorId.toUpperCase()) {
      case 'ANCHOR_A':
        return 'A';
      case 'ANCHOR_B':
        return 'B';
      case 'ANCHOR_C':
        return 'C';
      case 'ANCHOR_D':
        return 'D';
      default:
        return 'A';
    }
  }

  /// Builds the cross-platform 128-bit Service UUID encoding session + anchor role.
  static String buildServiceUuid(String sessionCode, String anchorId) {
    final cleanSession = normalizeSessionCode(sessionCode);
    final role = anchorIdToRoleInt(anchorId);
    return '$uuidPrefix-$cleanSession-000$role-$uuidSuffix';
  }

  /// Parses a scanned BLE Service UUID back into (sessionCode, anchorId).
  /// Returns null for any non-TopoSurvey UUID.
  static ParsedBeaconIdentity? parseServiceUuid(String uuid) {
    final lower = uuid.trim().toLowerCase();
    final regex = RegExp(
      r'^70500000-([0-9]{4})-000([1-4])-8000-00805f9b34fb$',
    );
    final match = regex.firstMatch(lower);
    if (match == null) return null;

    final sessionCode = match.group(1)!;
    final roleInt = int.tryParse(match.group(2)!) ?? 0;
    final anchorId = roleIntToAnchorId(roleInt);
    if (anchorId == null) return null;

    return ParsedBeaconIdentity(sessionCode: sessionCode, anchorId: anchorId);
  }

  /// Builds the short Local Name used by iOS CoreBluetooth alongside the UUID.
  static String buildLocalName(String sessionCode, String anchorId) {
    final cleanSession = normalizeSessionCode(sessionCode);
    final letter = anchorIdToLetter(anchorId);
    return 'TP$cleanSession$letter';
  }

  /// Parses the short Local Name (e.g. "TP1001A") as a fallback identifier.
  static ParsedBeaconIdentity? parseLocalName(String name) {
    final upper = name.trim().toUpperCase();
    final regex = RegExp(r'^TP([0-9]{4})([A-D])$');
    final match = regex.firstMatch(upper);
    if (match == null) return null;

    final sessionCode = match.group(1)!;
    final letter = match.group(2)!;
    return ParsedBeaconIdentity(
      sessionCode: sessionCode,
      anchorId: 'ANCHOR_$letter',
    );
  }

  /// Encodes barometric pressure (800..1200 hPa) into a 16-bit unsigned integer
  /// with 0.01 hPa precision (~8 cm altitude resolution). Returns 0 if unavailable.
  static int encodePressureHpa(double? pressureHpa) {
    if (pressureHpa == null || pressureHpa < 800.0 || pressureHpa > 1200.0) {
      return 0;
    }
    return ((pressureHpa - 800.0) * 100.0).round().clamp(1, 65535);
  }

  /// Decodes the 16-bit integer back into hPa. Returns null if 0 (sensor unavailable).
  static double? decodePressureHpa(int encoded) {
    if (encoded <= 0 || encoded > 65535) return null;
    return 800.0 + (encoded / 100.0);
  }

  /// Parses Android's 5-byte Scan Response Manufacturer Data telemetry.
  static ParsedAndroidTelemetry? parseManufacturerTelemetry(List<int> bytes) {
    if (bytes.length < 5) return null;
    final role = bytes[0];
    final anchorId = roleIntToAnchorId(role);
    if (anchorId == null) return null;

    // Signed int8 conversion for txPower (e.g. 0xC5 -> -59 dBm)
    final rawTx = bytes[1] & 0xFF;
    final signedTx = rawTx >= 128 ? rawTx - 256 : rawTx;

    final encodedPressure = ((bytes[2] & 0xFF) << 8) | (bytes[3] & 0xFF);
    final pressure = decodePressureHpa(encodedPressure);
    final seq = bytes[4] & 0xFF;

    return ParsedAndroidTelemetry(
      anchorId: anchorId,
      txPower: signedTx.toDouble(),
      pressureHpa: pressure,
      sequence: seq,
    );
  }

  // =========================================================================
  // RUNTIME PERMISSIONS (Android 12+ & iOS)
  // =========================================================================

  /// Requests all required Bluetooth & Location runtime permissions clearly.
  static Future<BlePermissionResult> requestBlePermissions({
    required bool forAnchor,
  }) async {
    if (kIsWeb) {
      return const BlePermissionResult(
        granted: false,
        message: 'BLE tidak didukung di browser web.',
      );
    }

    try {
      if (Platform.isAndroid) {
        final permissions = <Permission>[
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.locationWhenInUse,
          if (forAnchor) Permission.bluetoothAdvertise,
        ];

        final statuses = await permissions.request();
        final denied = <String>[];
        bool permanentlyDenied = false;

        void check(Permission p, String label) {
          final status = statuses[p];
          if (status == null) return;
          if (status.isPermanentlyDenied) {
            permanentlyDenied = true;
            denied.add(label);
          } else if (!status.isGranted) {
            denied.add(label);
          }
        }

        check(Permission.bluetoothScan, 'Pindai Bluetooth');
        check(Permission.bluetoothConnect, 'Koneksi Bluetooth');
        if (forAnchor) {
          check(Permission.bluetoothAdvertise, 'Pancar BLE Beacon');
        }
        check(Permission.locationWhenInUse, 'Lokasi (GPS/BLE)');

        if (denied.isEmpty) {
          return const BlePermissionResult(
            granted: true,
            message: 'Semua izin Bluetooth & Lokasi telah diberikan.',
          );
        }

        return BlePermissionResult(
          granted: false,
          permanentlyDenied: permanentlyDenied,
          message:
              'Izin belum aktif: ${denied.join(", ")}. ${permanentlyDenied ? "Buka Pengaturan HP untuk mengaktifkan." : "Silakan izinkan agar HP bisa saling mendeteksi."}',
        );
      }

      if (Platform.isIOS) {
        final statuses = await [
          Permission.bluetooth,
          Permission.locationWhenInUse,
        ].request();

        final btStatus = statuses[Permission.bluetooth];
        final locStatus = statuses[Permission.locationWhenInUse];
        final permDenied = (btStatus?.isPermanentlyDenied ?? false) ||
            (locStatus?.isPermanentlyDenied ?? false);

        if (btStatus?.isGranted == true) {
          return const BlePermissionResult(
            granted: true,
            message: 'Izin Bluetooth iOS aktif.',
          );
        }

        return BlePermissionResult(
          granted: false,
          permanentlyDenied: permDenied,
          message:
              'Izin Bluetooth iOS diperlukan agar iPhone bisa mendeteksi / memancarkan sinyal Base.',
        );
      }

      return const BlePermissionResult(
        granted: true,
        message: 'Platform desktop.',
      );
    } catch (e) {
      return BlePermissionResult(
        granted: false,
        message: 'Gagal meminta izin Bluetooth: $e',
      );
    }
  }

  static Future<void> openSystemSettings() async {
    await openAppSettings();
  }

  // =========================================================================
  // NATIVE METHOD CHANNEL CALLS
  // =========================================================================

  Future<BleHardwareStatus> checkHardwareSupport() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return const BleHardwareStatus(
        supported: false,
        bluetoothEnabled: false,
        isAdvertising: false,
        platform: 'unsupported',
      );
    }

    try {
      final res = await _channel
          .invokeMapMethod<String, dynamic>('isAdvertisingSupported');
      if (res == null) {
        return const BleHardwareStatus(
          supported: false,
          bluetoothEnabled: false,
          isAdvertising: false,
          platform: 'unknown',
        );
      }
      _isAdvertising = res['isAdvertising'] == true;
      return BleHardwareStatus(
        supported: res['supported'] == true,
        bluetoothEnabled: res['bluetoothEnabled'] == true,
        isAdvertising: _isAdvertising,
        platform: (res['platform'] as String?) ?? 'unknown',
      );
    } catch (_) {
      return const BleHardwareStatus(
        supported: false,
        bluetoothEnabled: false,
        isAdvertising: false,
        platform: 'error',
      );
    }
  }

  /// Starts native BLE beacon advertising on Android or iOS.
  /// Returns null on success, or an error message string on failure.
  Future<String?> startAdvertising({
    required String sessionCode,
    required String anchorId,
    int txPower = -59,
    double? pressureHpa,
    int seq = 0,
  }) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return 'Pemancar BLE hanya tersedia di Android dan iOS.';
    }

    final serviceUuid = buildServiceUuid(sessionCode, anchorId);
    final localName = buildLocalName(sessionCode, anchorId);
    final roleInt = anchorIdToRoleInt(anchorId);
    final pressureEncoded = encodePressureHpa(pressureHpa);

    try {
      await _channel.invokeMethod('startAdvertising', {
        'serviceUuid': serviceUuid,
        'localName': localName,
        'anchorRole': roleInt,
        'txPower': txPower,
        'pressureEncoded': pressureEncoded,
        'seq': seq & 0xFF,
      });
      _isAdvertising = true;
      return null;
    } on PlatformException catch (e) {
      _isAdvertising = false;
      return e.message ?? 'Gagal memancarkan sinyal BLE (${e.code}).';
    } catch (e) {
      _isAdvertising = false;
      return 'Gagal memulai BLE Advertiser: $e';
    }
  }

  Future<void> stopAdvertising() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      await _channel.invokeMethod('stopAdvertising');
    } catch (_) {}
    _isAdvertising = false;
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': enabled});
    } catch (_) {}
  }
}
