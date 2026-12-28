import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:topo_survey/models/anchor_node.dart';
import 'package:topo_survey/services/barometer_elevation_service.dart';
import 'package:topo_survey/services/ble_advertiser_service.dart';
import 'package:topo_survey/services/ble_ranging_service.dart';
import 'package:topo_survey/services/gps_location_service.dart';
import 'package:topo_survey/services/multilateration_engine.dart';

void main() {
  group('1. Protokol BLE Cross-Platform Android <-> iOS (UUID + Kode Sesi)', () {
    test('Encode & decode 128-bit Service UUID dengan Kode Sesi 4 digit', () {
      final uuidA = BleAdvertiserService.buildServiceUuid('4821', 'ANCHOR_A');
      final uuidB = BleAdvertiserService.buildServiceUuid('4821', 'ANCHOR_B');
      final uuidC = BleAdvertiserService.buildServiceUuid('4821', 'ANCHOR_C');

      expect(uuidA, equals('70500000-4821-0001-8000-00805f9b34fb'));
      expect(uuidB, equals('70500000-4821-0002-8000-00805f9b34fb'));
      expect(uuidC, equals('70500000-4821-0003-8000-00805f9b34fb'));

      final parsedA = BleAdvertiserService.parseServiceUuid(uuidA);
      expect(parsedA, isNotNull);
      expect(parsedA!.sessionCode, equals('4821'));
      expect(parsedA.anchorId, equals('ANCHOR_A'));

      // UUID asing harus dikembalikan null
      expect(
        BleAdvertiserService.parseServiceUuid(
          '0000180f-0000-1000-8000-00805f9b34fb',
        ),
        isNull,
      );
    });

    test('Encode & decode Local Name iOS fallback & telemetri barometer Android', () {
      final localName = BleAdvertiserService.buildLocalName('77', 'ANCHOR_B');
      expect(localName, equals('TP0077B'));

      final parsedName = BleAdvertiserService.parseLocalName(localName);
      expect(parsedName, isNotNull);
      expect(parsedName!.sessionCode, equals('0077'));
      expect(parsedName.anchorId, equals('ANCHOR_B'));

      // Barometer encoding precision 0.01 hPa
      final enc = BleAdvertiserService.encodePressureHpa(1008.45);
      final dec = BleAdvertiserService.decodePressureHpa(enc);
      expect(dec, closeTo(1008.45, 0.01));

      // Parse 5-byte Android Scan Response manufacturer payload
      final payload = [
        1, // ANCHOR_A
        (-62) & 0xFF, // txPower = -62 dBm
        (enc >> 8) & 0xFF,
        enc & 0xFF,
        7, // seq
      ];
      final telemetry = BleAdvertiserService.parseManufacturerTelemetry(payload);
      expect(telemetry, isNotNull);
      expect(telemetry!.anchorId, equals('ANCHOR_A'));
      expect(telemetry.txPower, equals(-62.0));
      expect(telemetry.pressureHpa, closeTo(1008.45, 0.01));
    });
  });

  group('2. BLE Ranging Scanner: Isolasi Sesi, Anti-HP Asing & Kalibrasi Per-Base', () {
    test('Tolak HP asing, tolak sesi kelompok lain, terima sesi sendiri', () {
      final ble = BleRangingService(
        sessionCode: '1234',
        minRssiThreshold: -92.0,
      );

      // 1. HP asing / smartwatch tanpa UUID TopoSurvey -> DITOLAK
      expect(
        ble.evaluateScanPacket(
          serviceUuids: ['0000fe9f-0000-1000-8000-00805f9b34fb'],
          advName: 'Galaxy Watch',
          rssi: -55,
        ),
        equals(ScanPacketOutcome.droppedForeign),
      );

      // 2. Kelompok lain yang pakai TopoSurvey tapi beda Kode Sesi (9999) -> DITOLAK
      expect(
        ble.evaluateScanPacket(
          serviceUuids: [
            BleAdvertiserService.buildServiceUuid('9999', 'ANCHOR_A'),
          ],
          advName: '',
          rssi: -60,
        ),
        equals(ScanPacketOutcome.droppedWrongSession),
      );

      // 3. Sinyal sesi benar tapi terlalu lemah (< -92 dBm) -> DITOLAK
      expect(
        ble.evaluateScanPacket(
          serviceUuids: [
            BleAdvertiserService.buildServiceUuid('1234', 'ANCHOR_A'),
          ],
          advName: '',
          rssi: -98,
        ),
        equals(ScanPacketOutcome.droppedWeakRssi),
      );

      // 4. Base A dari sesi yang sama dan sinyal kuat -> DITERIMA
      expect(
        ble.evaluateScanPacket(
          serviceUuids: [
            BleAdvertiserService.buildServiceUuid('1234', 'ANCHOR_A'),
          ],
          advName: '',
          rssi: -65,
        ),
        equals(ScanPacketOutcome.accepted),
      );

      // 5. Base B dari iPhone (Local Name fallback) -> DITERIMA
      expect(
        ble.evaluateScanPacket(
          serviceUuids: [],
          advName: 'TP1234B',
          rssi: -70,
        ),
        equals(ScanPacketOutcome.accepted),
      );

      expect(ble.activeSignals.length, equals(2));
      expect(ble.filterStats.droppedForeignCount, equals(2));
      expect(ble.filterStats.droppedWeakRssiCount, equals(1));
      expect(ble.filterStats.validPacketsCount, equals(2));

      ble.dispose();
    });

    test('Kalibrasi TxPower per-Base membedakan antena HP berbeda', () {
      final ble = BleRangingService(sessionCode: '1001', pathLossExponent: 2.0);
      ble.setTxPowerForAnchor('ANCHOR_A', -55.0);
      ble.setTxPowerForAnchor('ANCHOR_B', -65.0);

      // Pada RSSI -65 dBm:
      // Base A (A=-55) -> jarak = 10^(( -55 - -65 ) / 20) = 10^0.5 = 3.16 m
      // Base B (A=-65) -> jarak = 10^(0) = 1.00 m
      ble.evaluateScanPacket(
        serviceUuids: [BleAdvertiserService.buildServiceUuid('1001', 'ANCHOR_A')],
        advName: '',
        rssi: -65,
      );
      ble.evaluateScanPacket(
        serviceUuids: [BleAdvertiserService.buildServiceUuid('1001', 'ANCHOR_B')],
        advName: '',
        rssi: -65,
      );

      expect(ble.currentDistances['ANCHOR_A'], closeTo(3.16, 0.05));
      expect(ble.currentDistances['ANCHOR_B'], closeTo(1.00, 0.05));
      ble.dispose();
    });
  });

  group('3. Geometri Meteran Segitiga, Trilaterasi & Elevasi Barometer', () {
    test('Hitung koordinat Base C otomatis dari panjang 3 sisi segitiga meteran', () {
      // Segitiga siku-siku 6-8-10: A=(0,0), B=(10,0), dAC=6, dBC=8 -> C=(3.6, 4.8)
      final c = MultilaterationEngine.computeTriangleAnchorC(
        dAB: 10.0,
        dAC: 6.0,
        dBC: 8.0,
      );
      expect(c, isNotNull);
      expect(c!.x, closeTo(3.6, 0.001));
      expect(c.y, closeTo(4.8, 0.001));

      // Garis lurus / kolinear (5 + 5 == 10) harus ditolak (null)
      expect(
        MultilaterationEngine.computeTriangleAnchorC(
          dAB: 10.0,
          dAC: 5.0,
          dBC: 5.0,
        ),
        isNull,
      );
    });

    test('Trilaterasi 3-Base (4 HP) & Bilaterasi 2-Base (3 HP) akurat', () {
      final a = AnchorNode(id: 'ANCHOR_A', name: 'A', x: 0.0, y: 0.0, z: 0.0);
      final b = AnchorNode(id: 'ANCHOR_B', name: 'B', x: 10.0, y: 0.0, z: 0.0);
      final c = AnchorNode(id: 'ANCHOR_C', name: 'C', x: 5.0, y: 8.66, z: 0.0);

      // Titik target sebenarnya: (5.0, 4.0, Z=1.25)
      final rA = a.distanceTo(5.0, 4.0);
      final rB = b.distanceTo(5.0, 4.0);
      final rC = c.distanceTo(5.0, 4.0);

      // 3 Base (4 HP)
      final res3 = MultilaterationEngine.solve(
        anchors: [a, b, c],
        measuredDistances: {'ANCHOR_A': rA, 'ANCHOR_B': rB, 'ANCHOR_C': rC},
        differentialElevationZ: 1.25,
      );
      expect(res3, isNotNull);
      expect(res3!.activeAnchorCount, equals(3));
      expect(res3.x, closeTo(5.0, 0.05));
      expect(res3.y, closeTo(4.0, 0.05));
      expect(res3.z, closeTo(1.25, 0.01));

      // 2 Base (3 HP)
      final res2 = MultilaterationEngine.solve(
        anchors: [a, b],
        measuredDistances: {'ANCHOR_A': rA, 'ANCHOR_B': rB},
        differentialElevationZ: 1.25,
        surveySidePositive: true,
      );
      expect(res2, isNotNull);
      expect(res2!.activeAnchorCount, equals(2));
      expect(res2.x, closeTo(5.0, 0.05));
      expect(res2.y, closeTo(4.0, 0.05));
    });

    test('Rumus Barometer Diferensial ISA menghitung beda tinggi naik/turun', () {
      // Tekanan turun ~0.12 hPa per kenaikan ~1 meter
      final elevHigher = BarometerElevationService.calculateRelativeElevation(
        roverPressureHpa: 1013.01,
        baseAnchorPressureHpa: 1013.25,
        anchorElevationMeters: 0.0,
      );
      expect(elevHigher, greaterThan(1.5));
      expect(elevHigher, lessThan(2.5));
    });
  });

  group('4. Filter GPS Anti-Drift & Scattering', () {
    test('Tolak GPS akurasi buruk (>5m), diam (<1m), dan outlier kecepatan', () {
      final gps = GpsLocationService(
        accuracyThreshold: 5.0,
        minDisplacement: 1.0,
        maxSpeedThreshold: 4.5,
      );
      final t0 = DateTime.now();

      Position makePos(double lat, double lon, double acc, DateTime ts) =>
          Position(
            latitude: lat,
            longitude: lon,
            timestamp: ts,
            accuracy: acc,
            altitude: 10.0,
            altitudeAccuracy: 1.0,
            heading: 0.0,
            headingAccuracy: 1.0,
            speed: 0.0,
            speedAccuracy: 0.0,
          );

      // Akurasi buruk -> ditolak
      expect(
        gps.evaluatePosition(makePos(-6.2, 106.8, 9.0, t0)),
        equals(LocationFilterStatus.rejectedLowAccuracy),
      );
      // Akurasi baik -> diterima
      expect(
        gps.evaluatePosition(makePos(-6.2, 106.8, 3.0, t0)),
        equals(LocationFilterStatus.accepted),
      );
      // Bergeser 0.2m (diam) -> ditolak
      expect(
        gps.evaluatePosition(
          makePos(-6.200002, 106.8, 3.0, t0.add(const Duration(seconds: 2))),
        ),
        equals(LocationFilterStatus.rejectedStationary),
      );
      // Melompat 50m dalam 1 detik -> ditolak outlier
      expect(
        gps.evaluatePosition(
          makePos(-6.20045, 106.8, 3.0, t0.add(const Duration(seconds: 1))),
        ),
        equals(LocationFilterStatus.rejectedOutlierSpeed),
      );

      gps.dispose();
    });
  });
}
