import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import '../models/anchor_node.dart';
import '../models/survey_point.dart';
import '../services/barometer_elevation_service.dart';
import '../services/ble_advertiser_service.dart';
import '../services/ble_ranging_service.dart';
import '../services/gps_location_service.dart';
import '../services/multilateration_engine.dart';

enum DeviceRole { rover, anchor }

class _PrefKeys {
  static const sessionCode = 'v2_session_code';
  static const projectName = 'v2_project_name';
  static const surveySidePositive = 'v2_survey_side_positive';
  static const useThreeBases = 'v2_use_three_bases';
  static const distAB = 'v2_dist_ab';
  static const distAC = 'v2_dist_ac';
  static const distBC = 'v2_dist_bc';
  static const baseAZ = 'v2_base_a_z';
  static const blePathLossN = 'v2_ble_path_loss_n';
  static const bleMinRssi = 'v2_ble_min_rssi';
  static const blePerAnchorTx = 'v2_ble_per_anchor_tx';
  static const surveyPointsJson = 'v2_survey_points_json';
}

class SurveyState extends ChangeNotifier {
  // Services
  final BleAdvertiserService _advertiserService = BleAdvertiserService();
  final BleRangingService _bleService = BleRangingService();
  final BarometerElevationService _baroService = BarometerElevationService();
  final GpsLocationService _gpsService = GpsLocationService();

  // Role & Session Configuration
  DeviceRole _currentRole = DeviceRole.rover;
  String _selectedAnchorId = 'ANCHOR_A';
  String _sessionCode = '1001';
  String _projectName = 'Survey Topografi Lahan 01';
  bool _surveySidePositive = true;

  // Field Tape-Measure Base Geometry (realistic field setup!)
  bool _useThreeBases = true; // true = 4 HP (Base A,B,C + Rover), false = 3 HP (Base A,B + Rover)
  double _distAB = 10.0;
  double _distAC = 10.0;
  double _distBC = 10.0;
  double _baseAZ = 0.0; // Default Datum Lokal 0.0 m (bisa diisi MDPL jika diketahui)

  // Anchors State (derived cleanly from tape-measure distances)
  final List<AnchorNode> _anchors = [
    AnchorNode(id: 'ANCHOR_A', name: 'Base A (Patok 0,0)', x: 0.0, y: 0.0, z: 0.0),
    AnchorNode(id: 'ANCHOR_B', name: 'Base B (Sumbu X)', x: 10.0, y: 0.0, z: 0.0),
    AnchorNode(id: 'ANCHOR_C', name: 'Base C (Segitiga)', x: 5.0, y: 8.66, z: 0.0),
  ];

  // Recorded Survey Points (persisted automatically)
  final List<SurveyPoint> _surveyPoints = [];
  int _nextPointNumber = 1;

  // Live Rover & Sensor State
  Map<String, AnchorSignalSnapshot> _liveSignals = {};
  double? _liveLocalPressureHpa;
  double? _roverZeroPressureHpa; // Captured when user clicks "Set Nol Elevasi di Patok A"
  double? _gpsZeroAltitudeM; // Fallback zero elevation for phones without barometer
  Position? _lastFilteredGps;
  MultilaterationResult? _currentPositionResult;
  String _elevationSourceLabel = 'Menunggu sensor elevasi...';

  // Live Hardware / Permission Diagnostics (never silent!)
  bool _isScanning = false;
  bool _isAdvertising = false;
  String? _bleErrorMessage;
  bool _permissionPermanentlyDenied = false;
  BleHardwareStatus? _hardwareStatus;
  Timer? _anchorBaroRefreshTimer;
  int _advertiseSeq = 0;

  // Stream Subscriptions
  StreamSubscription? _bleSub;
  StreamSubscription? _baroSub;
  StreamSubscription? _gpsSub;

  // =========================================================================
  // GETTERS
  // =========================================================================

  DeviceRole get currentRole => _currentRole;
  String get selectedAnchorId => _selectedAnchorId;
  String get sessionCode => _sessionCode;
  String get projectName => _projectName;
  bool get surveySidePositive => _surveySidePositive;

  bool get useThreeBases => _useThreeBases;
  double get distAB => _distAB;
  double get distAC => _distAC;
  double get distBC => _distBC;
  double get baseAZ => _baseAZ;

  /// Only returns active anchors configured for the chosen setup (2 or 3 bases)
  List<AnchorNode> get activeConfiguredAnchors => _useThreeBases
      ? List.unmodifiable(_anchors)
      : List.unmodifiable(_anchors.take(2));

  List<AnchorNode> get anchors => activeConfiguredAnchors;
  List<SurveyPoint> get surveyPoints => List.unmodifiable(_surveyPoints);

  Map<String, AnchorSignalSnapshot> get liveSignals => _liveSignals;
  Map<String, double> get liveDistances => _bleService.currentDistances;
  Map<String, double> get liveRssi => _bleService.currentFilteredRssi;

  double? get liveLocalPressureHpa => _liveLocalPressureHpa;
  double? get roverZeroPressureHpa => _roverZeroPressureHpa;
  Position? get lastFilteredGps => _lastFilteredGps;
  bool get isBarometerAvailable => _baroService.isSensorAvailable;
  String get elevationSourceLabel => _elevationSourceLabel;

  MultilaterationResult? get currentPositionResult => _currentPositionResult;
  bool get isScanning => _isScanning;
  bool get isAdvertising => _isAdvertising;
  String? get bleErrorMessage => _bleErrorMessage;
  bool get permissionPermanentlyDenied => _permissionPermanentlyDenied;
  BleHardwareStatus? get hardwareStatus => _hardwareStatus;

  double get pathLossExponent => _bleService.pathLossExponent;
  double get bleMinRssiThreshold => _bleService.minRssiThreshold;
  BleScanFilterStats get bleFilterStats => _bleService.filterStats;

  double getAnchorTxPower(String anchorId) =>
      _bleService.getTxPowerForAnchor(anchorId);

  String get currentAnchorServiceUuid =>
      BleAdvertiserService.buildServiceUuid(_sessionCode, _selectedAnchorId);

  String get currentAnchorLocalName =>
      BleAdvertiserService.buildLocalName(_sessionCode, _selectedAnchorId);

  SurveyState() {
    _initServices();
    _loadPersistedData();
  }

  void _initServices() {
    _recomputeAnchorCoordinatesFromTape();

    _bleSub = _bleService.signalStream.listen((signals) {
      _liveSignals = Map.from(signals);
      if (_bleService.lastError != null) {
        _bleErrorMessage = _bleService.lastError;
      }
      _computeLiveRoverPosition();
      notifyListeners();
    });

    // Listen to local barometer (works on both Rover & Anchor phones!)
    _baroService.startListening();
    _baroSub = _baroService.pressureStream.listen((pressure) {
      _liveLocalPressureHpa = pressure;
      // Auto-capture initial zero pressure if user hasn't explicitly zeroed yet
      _roverZeroPressureHpa ??= pressure;
      _computeLiveRoverPosition();
      notifyListeners();
    });
  }

  // =========================================================================
  // PERSISTENCE (Local JSON file via path_provider — data survives restarts)
  // =========================================================================

  Future<File?> _getStateFile() async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/toposurvey_v2_state.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadPersistedData() async {
    try {
      final file = await _getStateFile();
      if (file == null || !await file.exists()) return;
      final content = await file.readAsString();
      if (content.isEmpty) return;

      final data = jsonDecode(content) as Map<String, dynamic>;

      _sessionCode = BleAdvertiserService.normalizeSessionCode(
        (data[_PrefKeys.sessionCode] as String?) ?? '1001',
      );
      _bleService.setSessionCode(_sessionCode);

      _projectName = (data[_PrefKeys.projectName] as String?) ??
          'Survey Topografi Lahan 01';
      _surveySidePositive =
          (data[_PrefKeys.surveySidePositive] as bool?) ?? true;

      _useThreeBases = (data[_PrefKeys.useThreeBases] as bool?) ?? true;
      _distAB = (data[_PrefKeys.distAB] as num?)?.toDouble() ?? 10.0;
      _distAC = (data[_PrefKeys.distAC] as num?)?.toDouble() ?? 10.0;
      _distBC = (data[_PrefKeys.distBC] as num?)?.toDouble() ?? 10.0;
      _baseAZ = (data[_PrefKeys.baseAZ] as num?)?.toDouble() ?? 0.0;
      _recomputeAnchorCoordinatesFromTape();

      _bleService.pathLossExponent =
          (data[_PrefKeys.blePathLossN] as num?)?.toDouble() ?? 2.2;
      _bleService.minRssiThreshold =
          (data[_PrefKeys.bleMinRssi] as num?)?.toDouble() ?? -92.0;

      final txMap = data[_PrefKeys.blePerAnchorTx];
      if (txMap is Map<String, dynamic>) {
        _bleService.loadPerAnchorTxPowers(
          txMap.map((k, v) => MapEntry(k, (v as num).toDouble())),
        );
      }

      final pointsList = data[_PrefKeys.surveyPointsJson];
      if (pointsList is List<dynamic>) {
        _surveyPoints.clear();
        for (final item in pointsList) {
          final p = SurveyPoint.fromJson(item as Map<String, dynamic>);
          _surveyPoints.add(p);
          if (p.pointNumber >= _nextPointNumber) {
            _nextPointNumber = p.pointNumber + 1;
          }
        }
      }

      notifyListeners();
    } catch (_) {
      // Fallback safely to defaults on first run or test environment
    }
  }

  Future<void> _persistAll() async {
    try {
      final file = await _getStateFile();
      if (file == null) return;
      final payload = {
        _PrefKeys.sessionCode: _sessionCode,
        _PrefKeys.projectName: _projectName,
        _PrefKeys.surveySidePositive: _surveySidePositive,
        _PrefKeys.useThreeBases: _useThreeBases,
        _PrefKeys.distAB: _distAB,
        _PrefKeys.distAC: _distAC,
        _PrefKeys.distBC: _distBC,
        _PrefKeys.baseAZ: _baseAZ,
        _PrefKeys.blePathLossN: _bleService.pathLossExponent,
        _PrefKeys.bleMinRssi: _bleService.minRssiThreshold,
        _PrefKeys.blePerAnchorTx: _bleService.perAnchorTxPower,
        _PrefKeys.surveyPointsJson:
            _surveyPoints.map((p) => p.toJson()).toList(),
      };
      await file.writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  Future<void> _saveSettings() => _persistAll();

  Future<void> _saveSurveyPoints() => _persistAll();

  // =========================================================================
  // ROLE, SESSION & FIELD GEOMETRY (TAPE MEASURE)
  // =========================================================================

  void setRole(DeviceRole role) {
    if (_currentRole == role) return;
    _currentRole = role;
    _bleErrorMessage = null;
    if (role == DeviceRole.rover && _isAdvertising) {
      stopAnchorBeacon();
    } else if (role == DeviceRole.anchor && _isScanning) {
      stopRoverSurvey();
    }
    notifyListeners();
  }

  void setSessionCode(String rawCode) {
    final normalized = BleAdvertiserService.normalizeSessionCode(rawCode);
    if (_sessionCode == normalized) return;
    _sessionCode = normalized;
    _bleService.setSessionCode(_sessionCode);
    _liveSignals = {};
    _currentPositionResult = null;
    _saveSettings();

    // If currently advertising as Anchor, immediately restart with the new session UUID
    if (_isAdvertising) {
      startAnchorBeacon();
    }
    notifyListeners();
  }

  void setProjectName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _projectName = trimmed;
    _saveSettings();
    notifyListeners();
  }

  void setSelectedAnchorId(String anchorId) {
    if (_selectedAnchorId == anchorId) return;
    _selectedAnchorId = anchorId;
    if (_isAdvertising) {
      startAnchorBeacon();
    }
    notifyListeners();
  }

  void toggleSurveySide() {
    _surveySidePositive = !_surveySidePositive;
    _computeLiveRoverPosition();
    _saveSettings();
    notifyListeners();
  }

  /// Updates anchor positions directly from real field tape-measure distances.
  /// Returns null on success, or an Indonesian validation error message.
  String? applyTapeMeasureGeometry({
    required bool useThreeBases,
    required double dAB,
    double? dAC,
    double? dBC,
    double? baseAZ,
  }) {
    if (dAB < 1.0 || dAB > 100.0) {
      return 'Jarak Base A–B harus antara 1 m sampai 100 m.';
    }

    if (useThreeBases) {
      final ac = dAC ?? _distAC;
      final bc = dBC ?? _distBC;
      final cCoords = MultilaterationEngine.computeTriangleAnchorC(
        dAB: dAB,
        dAC: ac,
        dBC: bc,
      );
      if (cCoords == null) {
        return 'Jarak A–B ($dAB m), A–C ($ac m), dan B–C ($bc m) tidak bisa membentuk segitiga! Pastikan ketiga patok tidak sejajar garis lurus dan jumlah dua sisi > sisi ketiga.';
      }
      _distAC = ac;
      _distBC = bc;
    }

    _useThreeBases = useThreeBases;
    _distAB = dAB;
    if (baseAZ != null) _baseAZ = baseAZ;

    _recomputeAnchorCoordinatesFromTape();
    _computeLiveRoverPosition();
    _saveSettings();
    notifyListeners();
    return null;
  }

  void _recomputeAnchorCoordinatesFromTape() {
    final cCoords = MultilaterationEngine.computeTriangleAnchorC(
      dAB: _distAB,
      dAC: _distAC,
      dBC: _distBC,
    );

    _anchors[0] = _anchors[0].copyWith(x: 0.0, y: 0.0, z: _baseAZ);
    _anchors[1] = _anchors[1].copyWith(x: _distAB, y: 0.0, z: _baseAZ);
    if (cCoords != null) {
      _anchors[2] = _anchors[2].copyWith(
        x: cCoords.x,
        y: cCoords.y,
        z: _baseAZ,
      );
    }
  }

  // =========================================================================
  // ANCHOR MODE: NATIVE BLE BEACON ADVERTISER (ANDROID & iOS)
  // =========================================================================

  Future<void> refreshHardwareStatus() async {
    _hardwareStatus = await _advertiserService.checkHardwareSupport();
    notifyListeners();
  }

  /// Requests permissions and starts broadcasting this phone as a BLE Base Anchor.
  Future<bool> startAnchorBeacon() async {
    _bleErrorMessage = null;
    _permissionPermanentlyDenied = false;
    notifyListeners();

    final perm = await BleAdvertiserService.requestBlePermissions(forAnchor: true);
    if (!perm.granted) {
      _bleErrorMessage = perm.message;
      _permissionPermanentlyDenied = perm.permanentlyDenied;
      _isAdvertising = false;
      notifyListeners();
      return false;
    }

    _hardwareStatus = await _advertiserService.checkHardwareSupport();
    final txInt = _bleService.getTxPowerForAnchor(_selectedAnchorId).round();

    final err = await _advertiserService.startAdvertising(
      sessionCode: _sessionCode,
      anchorId: _selectedAnchorId,
      txPower: txInt,
      pressureHpa: _liveLocalPressureHpa,
      seq: _advertiseSeq++,
    );

    if (err != null) {
      _bleErrorMessage = err;
      _isAdvertising = false;
      notifyListeners();
      return false;
    }

    _isAdvertising = true;
    _bleErrorMessage = null;

    // On Android, refresh Scan Response barometer pressure periodically every 4s
    _anchorBaroRefreshTimer?.cancel();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _anchorBaroRefreshTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!_isAdvertising || _liveLocalPressureHpa == null) return;
        _advertiserService.startAdvertising(
          sessionCode: _sessionCode,
          anchorId: _selectedAnchorId,
          txPower: _bleService.getTxPowerForAnchor(_selectedAnchorId).round(),
          pressureHpa: _liveLocalPressureHpa,
          seq: _advertiseSeq++,
        );
      });
    }

    notifyListeners();
    return true;
  }

  Future<void> stopAnchorBeacon() async {
    _anchorBaroRefreshTimer?.cancel();
    _anchorBaroRefreshTimer = null;
    await _advertiserService.stopAdvertising();
    _isAdvertising = false;
    notifyListeners();
  }

  // =========================================================================
  // ROVER MODE: BLE SCANNER + ELEVATION + GPS FALLBACK
  // =========================================================================

  Future<bool> startRoverSurvey() async {
    _bleErrorMessage = null;
    _permissionPermanentlyDenied = false;
    notifyListeners();

    final perm = await BleAdvertiserService.requestBlePermissions(forAnchor: false);
    if (!perm.granted) {
      _bleErrorMessage = perm.message;
      _permissionPermanentlyDenied = perm.permanentlyDenied;
      _isScanning = false;
      notifyListeners();
      return false;
    }

    _bleService.setSessionCode(_sessionCode);
    final err = await _bleService.startScanning();
    if (err != null) {
      _bleErrorMessage = err;
      _isScanning = false;
      notifyListeners();
      return false;
    }

    _isScanning = true;
    _bleErrorMessage = null;
    await _advertiserService.setKeepScreenOn(true);

    // Start filtered GPS stream for optional geo-referencing & altitude fallback
    final gpsStarted = await _gpsService.startListening();
    if (gpsStarted) {
      await _gpsSub?.cancel();
      _gpsSub = _gpsService.filteredPositionStream.listen((pos) {
        _lastFilteredGps = pos;
        if (_gpsZeroAltitudeM == null && pos.altitude != 0.0) {
          _gpsZeroAltitudeM = pos.altitude;
        }
        _computeLiveRoverPosition();
        notifyListeners();
      });
    }

    notifyListeners();
    return true;
  }

  Future<void> stopRoverSurvey() async {
    await _bleService.stopScanning();
    await _advertiserService.setKeepScreenOn(false);
    _gpsService.stopListening();
    await _gpsSub?.cancel();
    _gpsSub = null;
    _isScanning = false;
    notifyListeners();
  }

  Future<void> openAppPermissionSettings() async {
    await BleAdvertiserService.openSystemSettings();
  }

  /// Sets the current location (when standing at Patok Base A) as Elevation Datum Z = baseAZ.
  bool calibrateZeroElevationAtBaseA() {
    bool didCalibrate = false;
    if (_liveLocalPressureHpa != null) {
      _roverZeroPressureHpa = _liveLocalPressureHpa;
      didCalibrate = true;
    }
    if (_lastFilteredGps != null && _lastFilteredGps!.altitude != 0.0) {
      _gpsZeroAltitudeM = _lastFilteredGps!.altitude;
      didCalibrate = true;
    }
    if (didCalibrate) {
      _computeLiveRoverPosition();
      notifyListeners();
    }
    return didCalibrate;
  }

  // =========================================================================
  // CALIBRATION (PER-ANCHOR TXPOWER + PATH LOSS + RSSI CUTOFF)
  // =========================================================================

  void setAnchorTxPower(String anchorId, double txPowerDbm) {
    _bleService.setTxPowerForAnchor(anchorId, txPowerDbm);
    _computeLiveRoverPosition();
    _saveSettings();
    notifyListeners();
  }

  /// Measures the live filtered RSSI of a specific Base while standing 1 meter away.
  double? calibrateAnchorAt1m(String anchorId) {
    final snap = _liveSignals[anchorId];
    if (snap == null) return null;
    setAnchorTxPower(anchorId, snap.filteredRssi);
    return snap.filteredRssi;
  }

  void setBleCalibrationParams({
    double? pathLossExponent,
    double? minRssiThreshold,
  }) {
    if (pathLossExponent != null) {
      _bleService.pathLossExponent = pathLossExponent;
    }
    if (minRssiThreshold != null) {
      _bleService.minRssiThreshold = minRssiThreshold;
    }
    _computeLiveRoverPosition();
    _saveSettings();
    notifyListeners();
  }

  // =========================================================================
  // ELEVATION FUSION & MULTILATERATION
  // =========================================================================

  double _computeLiveElevationZ() {
    final baseASignal = _liveSignals['ANCHOR_A'];
    final remoteBaseAPressure = baseASignal?.remotePressureHpa;

    // Tier 1: True Differential Barometer (Base A Android broadcasts live hPa + Rover has barometer)
    if (_liveLocalPressureHpa != null && remoteBaseAPressure != null) {
      _elevationSourceLabel = 'Barometer Diferensial (vs Base A)';
      return BarometerElevationService.calculateRelativeElevation(
        roverPressureHpa: _liveLocalPressureHpa!,
        baseAnchorPressureHpa: remoteBaseAPressure,
        anchorElevationMeters: _baseAZ,
      );
    }

    // Tier 2: Relative Barometer on Rover (ideal for iPhone Rover zeroed at Base A!)
    if (_liveLocalPressureHpa != null && _roverZeroPressureHpa != null) {
      _elevationSourceLabel = 'Barometer Relatif (Nol di Patok A)';
      return BarometerElevationService.calculateRelativeElevation(
        roverPressureHpa: _liveLocalPressureHpa!,
        baseAnchorPressureHpa: _roverZeroPressureHpa!,
        anchorElevationMeters: _baseAZ,
      );
    }

    // Tier 3: Filtered GPS Altitude Fallback (for Android phones without barometer sensor)
    if (_lastFilteredGps != null && _lastFilteredGps!.altitude != 0.0) {
      _elevationSourceLabel = 'GPS Altitude (Fallback Tanpa Barometer)';
      final refAlt = _gpsZeroAltitudeM ?? _lastFilteredGps!.altitude;
      return _baseAZ + (_lastFilteredGps!.altitude - refAlt);
    }

    _elevationSourceLabel = 'Menunggu Barometer / GPS...';
    return _baseAZ;
  }

  void _computeLiveRoverPosition() {
    final z = _computeLiveElevationZ();
    final configured = activeConfiguredAnchors;
    final configuredIds = configured.map((a) => a.id).toSet();

    final filteredDistances = <String, double>{};
    for (final entry in _bleService.currentDistances.entries) {
      if (configuredIds.contains(entry.key)) {
        filteredDistances[entry.key] = entry.value;
      }
    }

    _currentPositionResult = MultilaterationEngine.solve(
      anchors: configured,
      measuredDistances: filteredDistances,
      differentialElevationZ: z,
      surveySidePositive: _surveySidePositive,
    );
  }

  // =========================================================================
  // RECORD & MANAGE SURVEY POINTS
  // =========================================================================

  SurveyPoint? recordCurrentPoint({
    String code = 'KONTUR',
    String note = '',
  }) {
    final pos = _currentPositionResult;
    if (pos == null) return null;

    final relativeElev = pos.z - _baseAZ;
    final activeDistances = Map<String, double>.from(_bleService.currentDistances);

    final point = SurveyPoint(
      id: 'PT_${DateTime.now().millisecondsSinceEpoch}',
      pointNumber: _nextPointNumber++,
      x: pos.x,
      y: pos.y,
      z: pos.z,
      relativeElevation: relativeElev,
      latitude: _lastFilteredGps?.latitude,
      longitude: _lastFilteredGps?.longitude,
      pressureHpa: _liveLocalPressureHpa,
      code: code,
      note: note,
      estimatedAccuracy: pos.residualError,
      timestamp: DateTime.now(),
      anchorDistances: activeDistances,
      calculationMethod: '${pos.methodUsed} | $_elevationSourceLabel',
    );

    _surveyPoints.add(point);
    _saveSurveyPoints();
    notifyListeners();
    return point;
  }

  void deletePoint(String id) {
    _surveyPoints.removeWhere((p) => p.id == id);
    _saveSurveyPoints();
    notifyListeners();
  }

  void clearPoints() {
    _surveyPoints.clear();
    _nextPointNumber = 1;
    _saveSurveyPoints();
    notifyListeners();
  }

  @override
  void dispose() {
    _anchorBaroRefreshTimer?.cancel();
    _bleSub?.cancel();
    _baroSub?.cancel();
    _gpsSub?.cancel();
    _advertiserService.stopAdvertising();
    _bleService.dispose();
    _baroService.dispose();
    _gpsService.dispose();
    super.dispose();
  }
}
