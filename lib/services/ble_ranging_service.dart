import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'ble_advertiser_service.dart';

class KalmanFilter1D {
  final double _q; // Process noise covariance
  final double _r; // Measurement noise covariance
  double _x = 0; // Value estimate
  double _p = 1.0; // Estimation error covariance
  double _k = 0; // Kalman gain
  bool _initialized = false;

  KalmanFilter1D({double processNoise = 0.015, double measurementNoise = 2.0})
      : _q = processNoise,
        _r = measurementNoise;

  double filter(double measurement) {
    if (!_initialized) {
      _x = measurement;
      _initialized = true;
      return _x;
    }

    // Prediction step
    _p = _p + _q;

    // Update step
    _k = _p / (_p + _r);
    _x = _x + _k * (measurement - _x);
    _p = (1 - _k) * _p;

    return _x;
  }

  void reset() {
    _initialized = false;
    _p = 1.0;
  }
}

/// Real-time telemetry snapshot for one detected Base Anchor.
class AnchorSignalSnapshot {
  final String anchorId;
  final double rawRssi;
  final double filteredRssi;
  final double distanceMeters;
  final DateTime lastSeen;
  final double? remotePressureHpa;
  final double? remoteTxPower;
  final int packetCount;

  const AnchorSignalSnapshot({
    required this.anchorId,
    required this.rawRssi,
    required this.filteredRssi,
    required this.distanceMeters,
    required this.lastSeen,
    this.remotePressureHpa,
    this.remoteTxPower,
    required this.packetCount,
  });

  double get ageSeconds =>
      DateTime.now().difference(lastSeen).inMilliseconds / 1000.0;
}

class BleScanFilterStats {
  final int validPacketsCount;
  final int droppedWeakRssiCount;
  final int droppedForeignCount;

  const BleScanFilterStats({
    required this.validPacketsCount,
    required this.droppedWeakRssiCount,
    required this.droppedForeignCount,
  });
}

enum ScanPacketOutcome {
  accepted,
  droppedForeign,
  droppedWrongSession,
  droppedWeakRssi,
}

/// Cross-platform BLE Ranging Scanner (Android & iOS) using structured
/// 128-bit Service UUIDs + Session Code filtering + Per-Anchor Calibration + Kalman 1D.
class BleRangingService {
  static const Duration staleAnchorTimeout = Duration(seconds: 8);

  final Map<String, KalmanFilter1D> _kalmanFilters = {};
  final Map<String, AnchorSignalSnapshot> _activeSignals = {};
  final Map<String, double> _perAnchorTxPower = {}; // Anchor ID -> calibrated A (dBm at 1m)

  final _signalStreamController =
      StreamController<Map<String, AnchorSignalSnapshot>>.broadcast();

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<BluetoothAdapterState>? _adapterStateSubscription;
  Timer? _staleCleanupTimer;
  bool _isScanning = false;
  String? _lastError;
  BluetoothAdapterState _adapterState = BluetoothAdapterState.unknown;

  // Session & Ranging Parameters
  String sessionCode;
  double defaultTxPowerAt1m; // Fallback A (dBm at 1m)
  double pathLossExponent; // n (2.0 = ruang terbuka, 2.2-2.8 = ada rumput/halangan)
  double minRssiThreshold; // Abaikan sinyal terlalu lemah (default -92 dBm)

  // Diagnostics Counters
  int _validPacketsCount = 0;
  int _droppedWeakRssiCount = 0;
  int _droppedForeignCount = 0;

  BleRangingService({
    this.sessionCode = '1001',
    this.defaultTxPowerAt1m = -59.0,
    this.pathLossExponent = 2.2,
    this.minRssiThreshold = -92.0,
  });

  Stream<Map<String, AnchorSignalSnapshot>> get signalStream =>
      _signalStreamController.stream;

  Map<String, AnchorSignalSnapshot> get activeSignals =>
      Map.unmodifiable(_activeSignals);

  Map<String, double> get currentDistances => {
        for (final entry in _activeSignals.entries)
          entry.key: entry.value.distanceMeters,
      };

  Map<String, double> get currentFilteredRssi => {
        for (final entry in _activeSignals.entries)
          entry.key: entry.value.filteredRssi,
      };

  Map<String, double> get perAnchorTxPower =>
      Map.unmodifiable(_perAnchorTxPower);

  bool get isScanning => _isScanning;
  String? get lastError => _lastError;
  BluetoothAdapterState get adapterState => _adapterState;

  BleScanFilterStats get filterStats => BleScanFilterStats(
        validPacketsCount: _validPacketsCount,
        droppedWeakRssiCount: _droppedWeakRssiCount,
        droppedForeignCount: _droppedForeignCount,
      );

  double getTxPowerForAnchor(String anchorId) {
    return _perAnchorTxPower[anchorId] ?? defaultTxPowerAt1m;
  }

  void setTxPowerForAnchor(String anchorId, double txPowerDbm) {
    _perAnchorTxPower[anchorId] = txPowerDbm;
    // Recalculate live distance immediately if this anchor is currently active
    final existing = _activeSignals[anchorId];
    if (existing != null) {
      final updatedDist = rssiToDistance(
        existing.filteredRssi,
        txPowerOverride: txPowerDbm,
      );
      _activeSignals[anchorId] = AnchorSignalSnapshot(
        anchorId: existing.anchorId,
        rawRssi: existing.rawRssi,
        filteredRssi: existing.filteredRssi,
        distanceMeters: updatedDist,
        lastSeen: existing.lastSeen,
        remotePressureHpa: existing.remotePressureHpa,
        remoteTxPower: existing.remoteTxPower,
        packetCount: existing.packetCount,
      );
      _signalStreamController.add(Map.from(_activeSignals));
    }
  }

  void loadPerAnchorTxPowers(Map<String, double> map) {
    _perAnchorTxPower
      ..clear()
      ..addAll(map);
  }

  void setSessionCode(String code) {
    final normalized = BleAdvertiserService.normalizeSessionCode(code);
    if (normalized == sessionCode) return;
    sessionCode = normalized;
    clearActiveSignals();
  }

  void clearActiveSignals() {
    _activeSignals.clear();
    _kalmanFilters.clear();
    _signalStreamController.add({});
  }

  /// Log-Distance Path Loss Model:
  ///   Distance = 10 ^ ((A - RSSI) / (10 * n))
  double rssiToDistance(double rssi, {double? txPowerOverride}) {
    if (rssi >= 0) return 0.1;
    final txA = txPowerOverride ?? defaultTxPowerAt1m;
    final exponent = (txA - rssi) / (10.0 * pathLossExponent);
    final dist = pow(10.0, exponent).toDouble();
    return dist.clamp(0.2, 120.0);
  }

  double distanceToExpectedRssi(double distance, {double? txPowerOverride}) {
    final txA = txPowerOverride ?? defaultTxPowerAt1m;
    if (distance <= 0.1) return txA;
    return txA - (10.0 * pathLossExponent * (log(distance) / ln10));
  }

  /// Pure, unit-testable packet evaluation pipeline for both Android & iOS advertisements.
  ScanPacketOutcome evaluateScanPacket({
    required List<String> serviceUuids,
    required String advName,
    required int rssi,
    Map<int, List<int>> manufacturerData = const {},
    DateTime? timestamp,
  }) {
    // 1. Identify TopoSurvey beacon via 128-bit structured Service UUID (primary, Android & iOS)
    ParsedBeaconIdentity? identity;
    for (final uuid in serviceUuids) {
      final parsed = BleAdvertiserService.parseServiceUuid(uuid);
      if (parsed != null) {
        identity = parsed;
        break;
      }
    }

    // 2. Fallback: iOS short local name ("TP1001A")
    if (identity == null && advName.isNotEmpty) {
      identity = BleAdvertiserService.parseLocalName(advName);
    }

    // 3. Drop all non-TopoSurvey devices (foreign smartphones, smartwatches, earbuds, etc.)
    if (identity == null) {
      _droppedForeignCount++;
      return ScanPacketOutcome.droppedForeign;
    }

    // 4. Enforce Session Code isolation (ignore other student teams in the same field!)
    final expectedSession =
        BleAdvertiserService.normalizeSessionCode(sessionCode);
    if (identity.sessionCode != expectedSession) {
      _droppedForeignCount++;
      return ScanPacketOutcome.droppedWrongSession;
    }

    // 5. RSSI cutoff filter (drop ultra-weak signals outside effective trilateration range)
    if (rssi < minRssiThreshold) {
      _droppedWeakRssiCount++;
      return ScanPacketOutcome.droppedWeakRssi;
    }

    // 6. Optional Android Scan Response telemetry (live remote barometer + txPower)
    double? remotePressure;
    double? remoteTxPower;
    final mBytes = manufacturerData[BleAdvertiserService.topoManufacturerId];
    if (mBytes != null) {
      final telemetry = BleAdvertiserService.parseManufacturerTelemetry(mBytes);
      if (telemetry != null) {
        remotePressure = telemetry.pressureHpa;
        remoteTxPower = telemetry.txPower;
      }
    }

    // 7. Apply 1D Kalman Filter & compute distance using per-anchor calibration
    final anchorId = identity.anchorId;
    _kalmanFilters.putIfAbsent(anchorId, () => KalmanFilter1D());
    final filteredRssi = _kalmanFilters[anchorId]!.filter(rssi.toDouble());

    final effectiveTxPower = _perAnchorTxPower[anchorId] ??
        remoteTxPower ??
        defaultTxPowerAt1m;
    final distance = rssiToDistance(
      filteredRssi,
      txPowerOverride: effectiveTxPower,
    );

    final prevCount = _activeSignals[anchorId]?.packetCount ?? 0;
    _activeSignals[anchorId] = AnchorSignalSnapshot(
      anchorId: anchorId,
      rawRssi: rssi.toDouble(),
      filteredRssi: filteredRssi,
      distanceMeters: distance,
      lastSeen: timestamp ?? DateTime.now(),
      remotePressureHpa: remotePressure,
      remoteTxPower: remoteTxPower,
      packetCount: prevCount + 1,
    );

    _validPacketsCount++;
    _signalStreamController.add(Map.from(_activeSignals));
    return ScanPacketOutcome.accepted;
  }

  /// Starts live BLE scanning with continuous RSSI updates (critical for iOS & Android).
  /// Returns null on success, or an error string describing why scan could not start.
  Future<String?> startScanning() async {
    _lastError = null;

    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      _lastError = 'Pemindaian BLE hanya berjalan di HP Android dan iOS.';
      return _lastError;
    }

    try {
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) {
        _lastError = 'Perangkat ini tidak mendukung Bluetooth Low Energy (BLE).';
        return _lastError;
      }

      // Check current Bluetooth adapter state
      _adapterState = await FlutterBluePlus.adapterState
          .where((s) => s != BluetoothAdapterState.unknown)
          .first
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () => FlutterBluePlus.adapterStateNow,
          );

      if (_adapterState != BluetoothAdapterState.on) {
        if (Platform.isAndroid) {
          try {
            await FlutterBluePlus.turnOn();
            _adapterState = await FlutterBluePlus.adapterState
                .where((s) => s == BluetoothAdapterState.on)
                .first
                .timeout(const Duration(seconds: 4));
          } catch (_) {
            _lastError =
                'Bluetooth mati. Silakan nyalakan Bluetooth di HP Anda lalu coba lagi.';
            return _lastError;
          }
        } else {
          _lastError =
              'Bluetooth iPhone mati. Nyalakan Bluetooth dari Pusat Kontrol atau Pengaturan iOS.';
          return _lastError;
        }
      }

      // Cancel previous listeners cleanly before restarting
      await _scanSubscription?.cancel();
      await _adapterStateSubscription?.cancel();
      _staleCleanupTimer?.cancel();

      _adapterStateSubscription = FlutterBluePlus.adapterState.listen((state) {
        _adapterState = state;
        if (state != BluetoothAdapterState.on) {
          _isScanning = false;
          _lastError = 'Bluetooth dimatikan. Nyalakan kembali untuk melacak Base.';
          _signalStreamController.add(Map.from(_activeSignals));
        }
      });

      // Listen to scan results BEFORE calling startScan so no packets are missed
      _scanSubscription = FlutterBluePlus.onScanResults.listen(
        (results) {
          for (final r in results) {
            final uuids = r.advertisementData.serviceUuids
                .map((g) => g.str)
                .toList(growable: false);
            final advName = r.advertisementData.advName.isNotEmpty
                ? r.advertisementData.advName
                : r.device.platformName;

            evaluateScanPacket(
              serviceUuids: uuids,
              advName: advName,
              rssi: r.rssi,
              manufacturerData: r.advertisementData.manufacturerData,
            );
          }
        },
        onError: (err) {
          _lastError = 'Error stream BLE: $err';
        },
      );

      // CRITICAL: continuousUpdates = true is mandatory so iOS & Android
      // continuously report updated RSSI readings as the surveyor walks!
      await FlutterBluePlus.startScan(
        continuousUpdates: true,
        continuousDivisor: 1,
        removeIfGone: staleAnchorTimeout,
        androidScanMode: AndroidScanMode.lowLatency,
        androidUsesFineLocation: true,
      );

      _isScanning = true;

      // Periodically evict stale anchors whose beacons went silent (> 8s)
      _staleCleanupTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final now = DateTime.now();
        final staleKeys = _activeSignals.entries
            .where((e) => now.difference(e.value.lastSeen) > staleAnchorTimeout)
            .map((e) => e.key)
            .toList();

        if (staleKeys.isNotEmpty) {
          for (final k in staleKeys) {
            _activeSignals.remove(k);
            _kalmanFilters.remove(k);
          }
          _signalStreamController.add(Map.from(_activeSignals));
        }
      });

      return null;
    } catch (e) {
      _isScanning = false;
      _lastError = 'Gagal memulai scan BLE: $e';
      return _lastError;
    }
  }

  Future<void> stopScanning() async {
    _staleCleanupTimer?.cancel();
    _staleCleanupTimer = null;
    try {
      if (FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.stopScan();
      }
    } catch (_) {}
    await _scanSubscription?.cancel();
    _scanSubscription = null;
    await _adapterStateSubscription?.cancel();
    _adapterStateSubscription = null;
    _isScanning = false;
  }

  void resetFilterStats() {
    _validPacketsCount = 0;
    _droppedWeakRssiCount = 0;
    _droppedForeignCount = 0;
  }

  void dispose() {
    stopScanning();
    _signalStreamController.close();
  }
}
